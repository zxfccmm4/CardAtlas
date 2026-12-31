import Foundation

struct WalletBackupFile: Sendable {
    let unit: String
    let url: URL
    let timestamp: Date?
}

struct WalletCardBackupInfo: Sendable {
    var assetBackups: [String: [WalletBackupFile]] = [:]
    var timestamps: [Date] = []

    var hasAny: Bool {
        !assetBackups.isEmpty || !timestamps.isEmpty
    }

    var earliest: Date? {
        timestamps.min()
    }
}

/// Manages per-card pre-modification manifests, applied catalog-card mappings,
/// and backup discovery under `Documents/Backups`.
final class WalletRecordStore: @unchecked Sendable {
    let stateDirectoryURL: URL
    private let recordsFileName = "_applied_records.json"

    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }()

    private static let shortStampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    init(stateDirectoryURL: URL? = nil) {
        if let stateDirectoryURL {
            self.stateDirectoryURL = stateDirectoryURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.stateDirectoryURL = base.appendingPathComponent("WalletSkinState", isDirectory: true)
        }
    }

    private func manifestURL(for hash: String) -> URL {
        stateDirectoryURL.appendingPathComponent("\(hash).json")
    }

    private var recordsURL: URL {
        stateDirectoryURL.appendingPathComponent(recordsFileName)
    }

    // MARK: - Manifests

    @discardableResult
    func ensureManifest(for hash: String, existingEntries: Set<String>) -> Bool {
        let url = manifestURL(for: hash)
        guard !FileManager.default.fileExists(atPath: url.path) else { return false }
        var existed: [String: Bool] = [:]
        for leaf in WalletConstants.cardAssetNames {
            existed[leaf] = existingEntries.contains(leaf)
        }
        let manifest = WalletCardStateManifest(
            hash: hash,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            originalExisted: existed
        )
        do {
            try FileManager.default.createDirectory(at: stateDirectoryURL, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(manifest)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    func loadManifest(for hash: String) -> WalletCardStateManifest? {
        guard let data = try? Data(contentsOf: manifestURL(for: hash)) else { return nil }
        return try? JSONDecoder().decode(WalletCardStateManifest.self, from: data)
    }

    func removeManifest(for hash: String) {
        try? FileManager.default.removeItem(at: manifestURL(for: hash))
    }

    // MARK: - Applied catalog record mapping

    func allRecords() -> [String: WalletAppliedRecord] {
        guard let data = try? Data(contentsOf: recordsURL) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([String: WalletAppliedRecord].self, from: data)) ?? [:]
    }

    func record(for hash: String) -> WalletAppliedRecord? {
        allRecords()[hash]
    }

    func saveRecord(_ record: WalletAppliedRecord) {
        var map = allRecords()
        map[record.walletHash] = record
        persistRecords(map)
    }

    func removeRecord(for hash: String) {
        var map = allRecords()
        guard map.removeValue(forKey: hash) != nil else { return }
        persistRecords(map)
    }

    private func persistRecords(_ map: [String: WalletAppliedRecord]) {
        do {
            try FileManager.default.createDirectory(at: stateDirectoryURL, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(map)
            try data.write(to: recordsURL, options: .atomic)
        } catch {
            // Non-fatal metadata write; actual Wallet backup manifest is stored separately.
        }
    }

    // MARK: - Backup discovery

    func backupSummary(backupRootURL: URL) -> WalletBackupSummary {
        let fm = FileManager.default
        guard let units = try? fm.contentsOfDirectory(
            at: backupRootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return WalletBackupSummary(unitCount: 0, fileCount: 0, pathDescription: WalletConstants.backupPathDescription)
        }
        var unitCount = 0
        var fileCount = 0
        for unit in units {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: unit.path, isDirectory: &isDir), isDir.boolValue else { continue }
            unitCount += 1
            if let enumerator = fm.enumerator(
                at: unit,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) {
                for case let url as URL in enumerator {
                    if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                        fileCount += 1
                    }
                }
            }
        }
        return WalletBackupSummary(unitCount: unitCount, fileCount: fileCount, pathDescription: WalletConstants.backupPathDescription)
    }

    func collectBackups(for hash: String, backupRootURL: URL) -> WalletCardBackupInfo {
        let fm = FileManager.default
        guard let units = try? fm.contentsOfDirectory(
            at: backupRootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return WalletCardBackupInfo()
        }

        var info = WalletCardBackupInfo()
        let cardMarker = "/Passes/Cards/\(hash)."

        for unit in units {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: unit.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let stamp = unit.lastPathComponent
            let date = parseStamp(stamp)
            guard let enumerator = fm.enumerator(
                at: unit,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            let resolvedUnitPath = unit.resolvingSymlinksInPath().path
            let prefix = resolvedUnitPath + "/"

            for case let fileURL as URL in enumerator {
                guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                let resolvedFilePath = fileURL.resolvingSymlinksInPath().path
                guard resolvedFilePath.hasPrefix(prefix) else { continue }
                let relative = String(resolvedFilePath.dropFirst(prefix.count))
                guard let range = relative.range(of: cardMarker) else { continue }
                let tail = String(relative[range.upperBound...])
                let parts = tail.split(separator: "/", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { continue }

                if let date { info.timestamps.append(date) }
                let container = parts[0]
                let leaf = parts[1]
                if container == "pkpass", WalletConstants.cardAssetNames.contains(leaf) {
                    info.assetBackups[leaf, default: []].append(
                        WalletBackupFile(unit: stamp, url: fileURL, timestamp: date)
                    )
                }
            }
        }
        return info
    }

    func parseStamp(_ stamp: String) -> Date? {
        if stamp.count >= 19, let date = Self.stampFormatter.date(from: String(stamp.prefix(19))) {
            return date
        }
        if stamp.count >= 15, let date = Self.shortStampFormatter.date(from: String(stamp.prefix(15))) {
            return date
        }
        return nil
    }
}
