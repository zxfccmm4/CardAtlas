import UIKit

/// Serialized, Swift 6-safe facade over the Wallet sandbox-access engine.
/// All blocking filesystem calls run on a dedicated serial `DispatchQueue`.
final class WalletSkinEngine: @unchecked Sendable {
    static let shared = WalletSkinEngine()

    private let backend: WalletAccessBackend
    private let recordStore: WalletRecordStore
    private let queue = DispatchQueue(label: "com.cardatlas.wallet-engine", qos: .userInitiated)
    private let artworkCache = NSCache<NSString, UIImage>()
    private let thumbnailCache = NSCache<NSString, UIImage>()

    init(
        backend: WalletAccessBackend = WalletBackendFactory.makeDefault(),
        recordStore: WalletRecordStore = WalletRecordStore()
    ) {
        self.backend = backend
        self.recordStore = recordStore
        artworkCache.countLimit = 16
        thumbnailCache.countLimit = 64
    }

    private func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    continuation.resume(returning: try work())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: work())
            }
        }
    }

    // MARK: - Access status & configuration

    func accessStatus() async -> WalletAccessStatus {
        await run { [backend] in backend.accessStatus() }
    }

    func setAccessRoute(_ route: WalletAccessRoute) async {
        await run { [backend] in backend.setAccessRoute(route) }
    }

    func resetAccessState() async {
        await run { [backend] in backend.resetAccessState() }
    }

    func setCarrierFolder(_ url: URL) async -> Bool {
        await run { [backend] in backend.setCarrierFolder(url) }
    }

    func accessLog() async -> String {
        await run { [backend] in backend.accessLog() }
    }

    // MARK: - Scanning & artwork previews

    func scanCards() async throws -> [WalletCard] {
        try await run { [backend] in
            let names: [String]
            do {
                names = try backend.listDirectory(WalletConstants.cardsRoot)
            } catch let error as WalletSkinError {
                throw error
            } catch {
                throw WalletSkinError.accessDenied(error.localizedDescription)
            }

            let hashes = names
                .filter { $0.hasSuffix(".pkpass") }
                .map { String($0.dropLast(".pkpass".count)) }
                .filter { !$0.isEmpty }
                .sorted()

            var cards: [WalletCard] = []
            for hash in hashes {
                let dir = "\(WalletConstants.cardsRoot)/\(hash).pkpass"
                let json = Self.readPassJSON(directory: dir, backend: backend)
                let hasAsset = WalletConstants.cardAssetNames.contains { backend.fileExists("\(dir)/\($0)") }
                guard WalletConstants.isCardFace(passJSON: json, hasCardFaceAsset: hasAsset) else { continue }
                let meta = WalletConstants.parseMetadata(from: json)
                let name = meta.name ?? String(localized: "wallet.card.default_name")
                let descPart = (meta.description != name) ? meta.description : nil
                let parts = [descPart, meta.suffix].compactMap { $0 }.filter { !$0.isEmpty }
                let detail = parts.isEmpty ? "Hash \(String(hash.prefix(12)))…" : parts.joined(separator: " · ")
                cards.append(WalletCard(hash: hash, directory: dir, name: name, detail: detail))
            }
            return cards
        }
    }

    private static func readPassJSON(directory: String, backend: WalletAccessBackend) -> [String: Any]? {
        guard let data = backend.readFile("\(directory)/pass.json", maxBytes: 256 * 1024),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json
    }

    func artworkImage(for card: WalletCard, forceReload: Bool = false, maxPixelSize: CGFloat = 0) async -> UIImage? {
        await run { [weak self, backend] in
            guard let self else { return nil }
            let useThumb = maxPixelSize > 0
            let cache = useThumb ? self.thumbnailCache : self.artworkCache
            let key = (useThumb ? "\(card.hash)-\(Int(maxPixelSize))" : card.hash) as NSString
            if !forceReload, let cached = cache.object(forKey: key) {
                return cached
            }
            for path in WalletConstants.candidateArtworkPaths(for: card) {
                guard let data = backend.readFile(path, maxBytes: 16 * 1024 * 1024) else { continue }
                if let image = WalletArtworkRenderer.decodeArtwork(data: data, maxPixelSize: maxPixelSize) {
                    cache.setObject(image, forKey: key)
                    return image
                }
            }
            return nil
        }
    }

    private func invalidateArtworkCache(for hash: String) {
        artworkCache.removeObject(forKey: hash as NSString)
        thumbnailCache.removeAllObjects()
    }

    // MARK: - Applying skins

    func applySkin(
        to card: WalletCard,
        pngData: Data,
        pdfData: Data,
        sourceRecord: WalletAppliedRecord? = nil,
        progress: (@Sendable (WalletApplyStep) -> Void)? = nil
    ) async throws {
        try await run { [weak self, backend, recordStore] in
            try Self.applySkinSync(
                to: card,
                pngData: pngData,
                pdfData: pdfData,
                sourceRecord: sourceRecord,
                backend: backend,
                recordStore: recordStore,
                progress: progress
            )
            self?.invalidateArtworkCache(for: card.hash)
        }
    }

    func applySkinBatch(
        to cards: [WalletCard],
        pngData: Data,
        pdfData: Data,
        catalogCardID: String? = nil,
        catalogCardTitle: String,
        assetID: String? = nil,
        clean: Bool = false,
        progress: (@Sendable (Int, Int, WalletCard) -> Void)? = nil
    ) async -> WalletBatchResult {
        await run { [weak self, backend, recordStore] in
            var succeeded: [WalletCard] = []
            var failures: [(cardName: String, message: String)] = []
            let total = cards.count

            for (index, card) in cards.enumerated() {
                progress?(index, total, card)
                let record = WalletAppliedRecord(
                    walletHash: card.hash,
                    catalogCardID: catalogCardID,
                    catalogCardTitle: catalogCardTitle,
                    assetID: assetID,
                    clean: clean,
                    appliedAt: Date()
                )
                do {
                    try Self.applySkinSync(
                        to: card,
                        pngData: pngData,
                        pdfData: pdfData,
                        sourceRecord: record,
                        backend: backend,
                        recordStore: recordStore,
                        progress: nil
                    )
                    self?.invalidateArtworkCache(for: card.hash)
                    succeeded.append(card)
                } catch {
                    failures.append((card.name, error.localizedDescription))
                }
            }
            return WalletBatchResult(succeeded: succeeded, failures: failures)
        }
    }

    private static func applySkinSync(
        to card: WalletCard,
        pngData: Data,
        pdfData: Data,
        sourceRecord: WalletAppliedRecord?,
        backend: WalletAccessBackend,
        recordStore: WalletRecordStore,
        progress: (@Sendable (WalletApplyStep) -> Void)?
    ) throws {
        let existingEntries: [String]
        do {
            existingEntries = try backend.listDirectory(card.directory)
        } catch {
            throw WalletSkinError.accessDenied("Could not inspect card folder: \(error.localizedDescription)")
        }
        let createdManifest = recordStore.ensureManifest(for: card.hash, existingEntries: Set(existingEntries))

        let assets: [(String, Data)] = [
            ("cardBackgroundCombined@3x.png", pngData),
            ("cardBackgroundCombined@2x.png", pngData),
            ("cardBackgroundCombined.pdf", pdfData),
        ]

        var wroteAny = false
        for (index, pair) in assets.enumerated() {
            let (leaf, data) = pair
            let fraction = 0.15 + Double(index) * 0.22
            progress?(WalletApplyStep(fraction: fraction, message: "Writing \(leaf)…"))
            do {
                try backend.writeFile("\(card.directory)/\(leaf)", data: data)
                wroteAny = true
            } catch {
                if createdManifest && !wroteAny {
                    recordStore.removeManifest(for: card.hash)
                }
                throw error
            }
        }

        _ = try clearCardCachesSync(for: card, backend: backend, progress: progress)
        if let sourceRecord {
            recordStore.saveRecord(sourceRecord)
        }
    }

    @discardableResult
    private static func clearCardCachesSync(
        for card: WalletCard,
        backend: WalletAccessBackend,
        progress: (@Sendable (WalletApplyStep) -> Void)?
    ) throws -> Int {
        var cleared = 0
        for ext in [".cache", ".pkcache"] {
            let cacheDir = "\(WalletConstants.cardsRoot)/\(card.hash)\(ext)"
            guard backend.fileExists(cacheDir) else { continue }
            for leaf in WalletConstants.cardCacheFiles {
                let path = "\(cacheDir)/\(leaf)"
                guard backend.fileExists(path) else { continue }
                progress?(WalletApplyStep(fraction: 0.85, message: "Clearing \(ext)/\(leaf)…"))
                try backend.deleteFile(path)
                cleared += 1
            }
        }
        return cleared
    }

    // MARK: - Restore & backups

    func canRestoreOriginal(for card: WalletCard) async -> Bool {
        await run { [backend, recordStore] in
            Self.canRestoreOriginalSync(hash: card.hash, backupRootURL: backend.backupRootURL, recordStore: recordStore)
        }
    }

    static func canRestoreOriginalSync(hash: String, backupRootURL: URL, recordStore: WalletRecordStore) -> Bool {
        let info = recordStore.collectBackups(for: hash, backupRootURL: backupRootURL)
        if !info.assetBackups.isEmpty { return true }
        if let manifest = recordStore.loadManifest(for: hash) {
            let anyCreatedToRemove = WalletConstants.cardAssetNames.contains { manifest.originalExisted[$0] == false }
            if anyCreatedToRemove { return true }
        }
        return info.hasAny
    }

    func backupSummary() async -> WalletBackupSummary {
        await run { [backend, recordStore] in
            recordStore.backupSummary(backupRootURL: backend.backupRootURL)
        }
    }

    func restoreOriginal(
        for card: WalletCard,
        progress: (@Sendable (WalletApplyStep) -> Void)? = nil
    ) async throws -> WalletRestoreResult {
        try await run { [weak self, backend, recordStore] in
            let result = try Self.restoreOriginalSync(
                for: card,
                backend: backend,
                recordStore: recordStore,
                progress: progress
            )
            self?.invalidateArtworkCache(for: card.hash)
            return result
        }
    }

    static func restoreOriginalSync(
        for card: WalletCard,
        backend: WalletAccessBackend,
        recordStore: WalletRecordStore,
        progress: (@Sendable (WalletApplyStep) -> Void)? = nil
    ) throws -> WalletRestoreResult {
        let info = recordStore.collectBackups(for: card.hash, backupRootURL: backend.backupRootURL)
        let manifest = recordStore.loadManifest(for: card.hash)
        guard manifest != nil || info.hasAny else {
            throw WalletSkinError.io(String(localized: "wallet.error.no_backup"))
        }

        let earliest = info.earliest
        var restoredFiles: [String] = []
        var removedFiles: [String] = []
        var missingOriginals: [String] = []

        for (index, leaf) in WalletConstants.cardAssetNames.enumerated() {
            let target = "\(card.directory)/\(leaf)"
            let backups = (info.assetBackups[leaf] ?? []).sorted { lhs, rhs in
                let lDate = lhs.timestamp ?? .distantFuture
                let rDate = rhs.timestamp ?? .distantFuture
                if lDate != rDate { return lDate < rDate }
                return lhs.unit < rhs.unit
            }

            var originalExisted = false
            var backupURL: URL?

            if let manifest, let existed = manifest.originalExisted[leaf] {
                originalExisted = existed
                if existed { backupURL = backups.first?.url }
            } else if let first = backups.first,
                      let firstDate = first.timestamp,
                      let earliest,
                      abs(firstDate.timeIntervalSince(earliest)) <= 60 {
                originalExisted = true
                backupURL = first.url
            }

            let stepFraction = 0.2 + Double(index) * 0.2
            if originalExisted {
                guard let url = backupURL, let data = try? Data(contentsOf: url) else {
                    missingOriginals.append(leaf)
                    continue
                }
                progress?(WalletApplyStep(fraction: stepFraction, message: "Restoring \(leaf)…"))
                try backend.restoreWriteFile(target, data: data)
                restoredFiles.append(leaf)
            } else if backend.fileExists(target) {
                progress?(WalletApplyStep(fraction: stepFraction, message: "Removing \(leaf)…"))
                try backend.restoreRemoveFile(target)
                removedFiles.append(leaf)
            }
        }

        if restoredFiles.isEmpty && removedFiles.isEmpty && !missingOriginals.isEmpty {
            throw WalletSkinError.io(
                "Original backup files (\(missingOriginals.joined(separator: ", "))) were not found in \(WalletConstants.backupPathDescription)."
            )
        }

        progress?(WalletApplyStep(fraction: 0.85, message: "Clearing Wallet caches…"))
        let cleared = try clearCardCachesSync(for: card, backend: backend, progress: progress)
        recordStore.removeRecord(for: card.hash)
        return WalletRestoreResult(restoredFiles: restoredFiles, removedFiles: removedFiles, clearedCaches: cleared)
    }

    // MARK: - Applied catalog card records

    func appliedRecord(for hash: String) async -> WalletAppliedRecord? {
        await run { [recordStore] in recordStore.record(for: hash) }
    }

    func allAppliedRecords() async -> [String: WalletAppliedRecord] {
        await run { [recordStore] in recordStore.allRecords() }
    }
}
