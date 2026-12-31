import Foundation
import Darwin

protocol WalletAccessBackend: Sendable {
    var backupRootURL: URL { get }
    var isSimulated: Bool { get }

    func accessStatus() -> WalletAccessStatus
    func setAccessRoute(_ route: WalletAccessRoute)
    func resetAccessState()
    func setCarrierFolder(_ url: URL) -> Bool
    func accessLog() -> String

    func listDirectory(_ path: String) throws -> [String]
    func readFile(_ path: String, maxBytes: Int) -> Data?
    func fileExists(_ path: String) -> Bool
    func writeFile(_ path: String, data: Data) throws
    func deleteFile(_ path: String) throws
    func restoreWriteFile(_ path: String, data: Data) throws
    func restoreRemoveFile(_ path: String) throws
}

#if !targetEnvironment(simulator)

/// Bridges blocking `wq_*` calls from `Vendor/WQAccess`.
/// Safe as `@unchecked Sendable` because `WalletSkinEngine` invokes every method
/// strictly on its dedicated serial dispatch queue.
final class LiveWQAccessBackend: WalletAccessBackend, @unchecked Sendable {
    var backupRootURL: URL {
        URL(fileURLWithPath: wq_backup_root(), isDirectory: true)
    }

    var isSimulated: Bool { false }

    private func hasDirectNoSandboxAccess() -> Bool {
        typealias SandboxCheckFn = @convention(c) (pid_t, UnsafePointer<CChar>?, Int32) -> Int32
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "sandbox_check") else {
            return false
        }
        let sandboxCheck = unsafeBitCast(sym, to: SandboxCheckFn.self)
        return sandboxCheck(getpid(), nil, 0) == 0
    }

    func accessStatus() -> WalletAccessStatus {
        let route = WalletAccessRoute(rawValue: Int(wq_access_route().rawValue)) ?? .auto
        return WalletAccessStatus(
            directAccess: hasDirectNoSandboxAccess(),
            worseQueryAvailable: wq_worse_query_available(),
            worseQuerySupportedOS: wq_worse_query_supported_os(),
            appGroup: wq_app_group(),
            hotdogCarrierState: Int(wq_hotdog_carrier_state().rawValue),
            hotdogStatus: wq_hotdog_status(),
            route: route,
            isSimulated: false
        )
    }

    func setAccessRoute(_ route: WalletAccessRoute) {
        if let value = WQAccessRoute(rawValue: route.rawValue) {
            wq_set_access_route(value)
        }
    }

    func resetAccessState() {
        wq_hotdog_reset()
        var err: NSString?
        _ = wq_reset_access_cache(&err)
    }

    func setCarrierFolder(_ url: URL) -> Bool {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        return wq_hotdog_set_carrier_url(url)
    }

    func accessLog() -> String {
        wq_log_text()
    }

    func listDirectory(_ path: String) throws -> [String] {
        var err: NSString?
        guard let names = wq_list(path, &err) else {
            let reason = err as String? ?? "Access denied"
            throw WalletSkinError.accessDenied(reason)
        }
        return names
    }

    func readFile(_ path: String, maxBytes: Int) -> Data? {
        wq_read(path, UInt(max(0, maxBytes)), nil)
    }

    func fileExists(_ path: String) -> Bool {
        var st = stat()
        return wq_stat(path, &st)
    }

    func writeFile(_ path: String, data: Data) throws {
        var err: NSString?
        let ok: Bool
        if fileExists(path) {
            ok = wq_write(path, data, &err)
        } else {
            ok = wq_create_file(path, data, &err)
        }
        if !ok {
            throw WalletSkinError.io("Could not write \((path as NSString).lastPathComponent): \(err as String? ?? "unknown error")")
        }
    }

    func deleteFile(_ path: String) throws {
        var err: NSString?
        if !wq_delete(path, &err) {
            throw WalletSkinError.io("Could not delete \((path as NSString).lastPathComponent): \(err as String? ?? "unknown error")")
        }
    }

    /// Direct POSIX write with `wq_grant` fallback so restoring original artwork
    /// does not create another backup copy.
    func restoreWriteFile(_ path: String, data: Data) throws {
        let dir = (path as NSString).deletingLastPathComponent

        func openTarget() -> Int32 {
            path.withCString { pointer in
                open(pointer, O_WRONLY | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o644)
            }
        }

        var fd = openTarget()
        if fd < 0 && (errno == EPERM || errno == EACCES) {
            _ = wq_grant(dir)
            fd = openTarget()
        }
        if fd < 0 && (errno == EPERM || errno == EACCES) {
            _ = wq_grant(path)
            fd = openTarget()
        }
        guard fd >= 0 else {
            throw WalletSkinError.io("Could not write \((path as NSString).lastPathComponent): \(String(cString: strerror(errno)))")
        }

        do {
            try data.withUnsafeBytes { raw in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
                var written = 0
                while written < data.count {
                    let n = write(fd, base.advanced(by: written), data.count - written)
                    if n < 0 {
                        if errno == EINTR { continue }
                        throw WalletSkinError.io("Write failed: \(String(cString: strerror(errno)))")
                    }
                    if n == 0 {
                        throw WalletSkinError.io("Write failed: short write")
                    }
                    written += n
                }
            }
            if ftruncate(fd, off_t(data.count)) != 0 {
                throw WalletSkinError.io("Truncate failed: \(String(cString: strerror(errno)))")
            }
            if fsync(fd) != 0 {
                throw WalletSkinError.io("Sync failed: \(String(cString: strerror(errno)))")
            }
        } catch {
            close(fd)
            throw error
        }
        if close(fd) != 0 {
            throw WalletSkinError.io("Close failed: \(String(cString: strerror(errno)))")
        }
    }

    func restoreRemoveFile(_ path: String) throws {
        let dir = (path as NSString).deletingLastPathComponent

        func unlinkTarget() -> Int32 {
            path.withCString { unlink($0) }
        }

        var rc = unlinkTarget()
        if rc != 0 && (errno == EPERM || errno == EACCES) {
            _ = wq_grant(dir)
            rc = unlinkTarget()
        }
        if rc != 0 && (errno == EPERM || errno == EACCES) {
            _ = wq_grant(path)
            rc = unlinkTarget()
        }
        if rc != 0 && errno != ENOENT {
            throw WalletSkinError.io("Could not remove \((path as NSString).lastPathComponent): \(String(cString: strerror(errno)))")
        }
    }
}

#else

/// Simulator backend: reports unavailable by default so device-only sandbox logic
/// never touches host paths. Pass `-mockWalletCards` to inspect the full UI flow.
final class SimulatorWalletBackend: WalletAccessBackend, @unchecked Sendable {
    private let mockEnabled: Bool
    private var route: WalletAccessRoute = .auto
    private var files: [String: Data] = [:]
    private var logs: [String] = ["[Simulator] Wallet access layer inactive on iOS Simulator."]

    let backupRootURL: URL

    var isSimulated: Bool { mockEnabled }

    init(mockEnabled: Bool = ProcessInfo.processInfo.arguments.contains("-mockWalletCards")) {
        self.mockEnabled = mockEnabled
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.backupRootURL = docs.appendingPathComponent("Backups", isDirectory: true)
        if mockEnabled {
            seedMockCards()
            logs.append("[Simulator] -mockWalletCards enabled with 3 demo cards.")
        }
    }

    private func seedMockCards() {
        let demos: [(String, [String: Any])] = [
            ("demo111111111111aaaa", [
                "organizationName": "Suica",
                "description": "JR East Suica",
                "transitType": "PKTransitTypeRail",
                "paymentInformation": ["primaryAccountNumberSuffix": "8842"],
            ]),
            ("demo222222222222bbbb", [
                "organizationName": "Visa",
                "description": "Debit Card",
                "paymentInformation": ["primaryAccountNumberSuffix": "4319"],
            ]),
            ("demo333333333333cccc", [
                "organizationName": "Mastercard",
                "description": "World Elite",
                "paymentInformation": ["primaryAccountNumberSuffix": "9012"],
            ]),
        ]
        for (hash, json) in demos {
            if let data = try? JSONSerialization.data(withJSONObject: json) {
                files["\(WalletConstants.cardsRoot)/\(hash).pkpass/pass.json"] = data
            }
            files["\(WalletConstants.cardsRoot)/\(hash).cache/FrontFace"] = Data()
        }
    }

    func accessStatus() -> WalletAccessStatus {
        guard mockEnabled else { return .simulatorUnavailable }
        return WalletAccessStatus(
            directAccess: false,
            worseQueryAvailable: false,
            worseQuerySupportedOS: false,
            appGroup: "group.com.cardatlas.app",
            hotdogCarrierState: 2,
            hotdogStatus: "Mock (Simulator)",
            route: route,
            isSimulated: true
        )
    }

    func setAccessRoute(_ route: WalletAccessRoute) {
        self.route = route
        logs.append("[Simulator] Route changed to \(route.rawValue).")
    }

    func resetAccessState() {
        logs.append("[Simulator] Access state reset.")
    }

    func setCarrierFolder(_ url: URL) -> Bool {
        logs.append("[Simulator] Carrier folder ignored: \(url.lastPathComponent)")
        return mockEnabled
    }

    func accessLog() -> String {
        logs.joined(separator: "\n")
    }

    func listDirectory(_ path: String) throws -> [String] {
        guard mockEnabled else { throw WalletSkinError.simulatorUnavailable }
        let prefix = path.hasSuffix("/") ? path : path + "/"
        var children = Set<String>()
        for key in files.keys where key.hasPrefix(prefix) {
            let tail = key.dropFirst(prefix.count)
            if let name = tail.split(separator: "/").first {
                children.insert(String(name))
            }
        }
        return children.sorted()
    }

    func readFile(_ path: String, maxBytes: Int) -> Data? {
        guard mockEnabled, let data = files[path] else { return nil }
        if maxBytes > 0, data.count > maxBytes { return data.prefix(maxBytes) }
        return data
    }

    func fileExists(_ path: String) -> Bool {
        guard mockEnabled else { return false }
        if files[path] != nil { return true }
        let prefix = path.hasSuffix("/") ? path : path + "/"
        return files.keys.contains { $0.hasPrefix(prefix) }
    }

    func writeFile(_ path: String, data: Data) throws {
        guard mockEnabled else { throw WalletSkinError.simulatorUnavailable }
        if let existing = files[path] {
            let stamp = Self.stamp()
            let dest = backupRootURL.appendingPathComponent(stamp + path)
            try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? existing.write(to: dest, options: .atomic)
        }
        files[path] = data
        logs.append("[Simulator] Wrote \(data.count) bytes to \(path)")
    }

    func deleteFile(_ path: String) throws {
        guard mockEnabled else { throw WalletSkinError.simulatorUnavailable }
        files[path] = nil
    }

    func restoreWriteFile(_ path: String, data: Data) throws {
        guard mockEnabled else { throw WalletSkinError.simulatorUnavailable }
        files[path] = data
    }

    func restoreRemoveFile(_ path: String) throws {
        guard mockEnabled else { throw WalletSkinError.simulatorUnavailable }
        files[path] = nil
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: Date())
    }
}

#endif

enum WalletBackendFactory {
    static func makeDefault() -> WalletAccessBackend {
        #if targetEnvironment(simulator)
        return SimulatorWalletBackend()
        #else
        return LiveWQAccessBackend()
        #endif
    }
}
