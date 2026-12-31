import CryptoKit
import Foundation
import Observation

/// Loads the compact catalog (preferring a newer cached remote snapshot over the bundled copy)
/// and performs lightweight incremental update checks via `/catalog-meta.json`.
@MainActor
@Observable
final class CatalogStore {
    nonisolated static let supportedSchemaVersion = 2
    private static let autoCheckInterval: TimeInterval = 6 * 3600
    private static let lastCheckDefaultsKey = "lastCatalogAutoCheckAt"

    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    enum CatalogSource: Equatable, Sendable {
        case bundled
        case remote
    }

    enum UpdateStatus: Equatable, Sendable {
        case idle
        case checking
        case downloading
        case upToDate
        case updated(count: Int)
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var catalog: Catalog?
    private(set) var searchIndex: SearchIndex?
    private(set) var loadDuration: TimeInterval = 0
    private(set) var source: CatalogSource = .bundled
    private(set) var updateStatus: UpdateStatus = .idle
    private(set) var lastCheckedAt: Date?

    private let cacheDirectory: URL
    private var currentSHA256: String?
    private var bundledGeneratedAt: String?

    init(cacheDirectory: URL? = nil) {
        self.cacheDirectory = cacheDirectory ?? Self.defaultCacheDirectory()
        if let ts = UserDefaults.standard.object(forKey: Self.lastCheckDefaultsKey) as? Double {
            self.lastCheckedAt = Date(timeIntervalSince1970: ts)
        }
    }

    private static func defaultCacheDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("CardAtlas", isDirectory: true)
    }

    private var cachedCatalogURL: URL { cacheDirectory.appendingPathComponent("catalog.json") }
    private var cachedMetaURL: URL { cacheDirectory.appendingPathComponent("catalog-meta.json") }

    // MARK: Pure helpers (nonisolated for background work & unit tests)

    nonisolated static func buildCatalog(from data: Data) throws -> (catalog: Catalog, index: SearchIndex) {
        let file = try JSONDecoder().decode(CatalogFile.self, from: data)
        let catalog = Catalog(file: file)
        let index = SearchIndex(catalog: catalog)
        return (catalog, index)
    }

    nonisolated static func loadBundledData() throws -> Data {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json") else {
            throw CatalogError.missingResource
        }
        return try Data(contentsOf: url)
    }

    nonisolated static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// True when the remote catalog is schema-compatible and strictly newer (or same timestamp with a different verified hash).
    nonisolated static func shouldUpdate(
        remote: CatalogMeta,
        currentGeneratedAt: String,
        currentSchemaVersion: Int,
        currentSHA256: String?
    ) -> Bool {
        guard remote.schemaVersion == supportedSchemaVersion,
              currentSchemaVersion == supportedSchemaVersion,
              remote.count > 0 else {
            return false
        }
        if remote.generatedAt > currentGeneratedAt { return true }
        if remote.generatedAt == currentGeneratedAt,
           let currentSHA256,
           !remote.sha256.isEmpty,
           remote.sha256.lowercased() != currentSHA256.lowercased() {
            return true
        }
        return false
    }

    // MARK: Initial load

    func load() async {
        if state == .loaded || state == .loading { return }
        state = .loading
        let started = Date()
        let cachedURL = cachedCatalogURL
        let metaURL = cachedMetaURL

        let result: Result<(Catalog, SearchIndex, CatalogSource, String?, String?), Error> =
            await Task.detached(priority: .userInitiated) {
                do {
                    let bundledData = try Self.loadBundledData()
                    let bundledBuilt = try Self.buildCatalog(from: bundledData)
                    let bundledDate = bundledBuilt.catalog.generatedAt
                    let bundledHash = Self.sha256Hex(bundledData)

                    if let remoteData = try? Data(contentsOf: cachedURL),
                       let remoteBuilt = try? Self.buildCatalog(from: remoteData),
                       remoteBuilt.catalog.schemaVersion == bundledBuilt.catalog.schemaVersion,
                       remoteBuilt.catalog.generatedAt > bundledDate {
                        let savedHash = (try? Data(contentsOf: metaURL))
                            .flatMap { try? JSONDecoder().decode(CatalogMeta.self, from: $0).sha256 }
                            ?? Self.sha256Hex(remoteData)
                        return .success((remoteBuilt.catalog, remoteBuilt.index, .remote, savedHash, bundledDate))
                    }
                    return .success((bundledBuilt.catalog, bundledBuilt.index, .bundled, bundledHash, bundledDate))
                } catch {
                    return .failure(error)
                }
            }.value

        switch result {
        case .success(let (catalog, index, src, hash, bundledDate)):
            self.catalog = catalog
            self.searchIndex = index
            self.source = src
            self.currentSHA256 = hash
            self.bundledGeneratedAt = bundledDate
            self.loadDuration = Date().timeIntervalSince(started)
            self.state = .loaded
        case .failure(let error):
            self.state = .failed(error.localizedDescription)
        }
    }

    // MARK: Incremental remote update check

    /// Runs a silent background check at most once every 6 hours.
    @discardableResult
    func checkForUpdatesIfNeeded() async -> UpdateStatus {
        if let lastCheckedAt, Date().timeIntervalSince(lastCheckedAt) < Self.autoCheckInterval {
            return .idle
        }
        return await checkForUpdates(manual: false)
    }

    @discardableResult
    func checkForUpdates(manual: Bool) async -> UpdateStatus {
        guard updateStatus != .checking && updateStatus != .downloading else { return updateStatus }
        guard let currentCatalog = catalog else { return .idle }

        updateStatus = .checking
        let metaRequest = URLRequest(
            url: ImageURLBuilder.catalogMetaURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 10
        )

        do {
            let (metaData, metaResp) = try await URLSession.shared.data(for: metaRequest)
            guard (metaResp as? HTTPURLResponse)?.statusCode == 200 else {
                throw CatalogError.httpStatus((metaResp as? HTTPURLResponse)?.statusCode ?? 0)
            }
            let remoteMeta = try JSONDecoder().decode(CatalogMeta.self, from: metaData)
            let now = Date()
            lastCheckedAt = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.lastCheckDefaultsKey)

            guard Self.shouldUpdate(
                remote: remoteMeta,
                currentGeneratedAt: currentCatalog.generatedAt,
                currentSchemaVersion: currentCatalog.schemaVersion,
                currentSHA256: currentSHA256
            ) else {
                updateStatus = .upToDate
                return .upToDate
            }

            updateStatus = .downloading
            let catalogRequest = URLRequest(
                url: ImageURLBuilder.catalogURL,
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: 45
            )
            let (catalogData, catalogResp) = try await URLSession.shared.data(for: catalogRequest)
            guard (catalogResp as? HTTPURLResponse)?.statusCode == 200 else {
                throw CatalogError.httpStatus((catalogResp as? HTTPURLResponse)?.statusCode ?? 0)
            }

            let cacheDir = cacheDirectory
            let targetCatalogURL = cachedCatalogURL
            let targetMetaURL = cachedMetaURL
            let verified: (Catalog, SearchIndex, String) = try await Task.detached(priority: .utility) {
                let actualHash = Self.sha256Hex(catalogData)
                if !remoteMeta.sha256.isEmpty && actualHash.lowercased() != remoteMeta.sha256.lowercased() {
                    throw CatalogError.checksumMismatch
                }
                let built = try Self.buildCatalog(from: catalogData)
                guard !built.catalog.cards.isEmpty,
                      built.catalog.schemaVersion == Self.supportedSchemaVersion else {
                    throw CatalogError.invalidCatalog
                }
                try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
                var dirURL = cacheDir
                var resourceValues = URLResourceValues()
                resourceValues.isExcludedFromBackup = true
                try? dirURL.setResourceValues(resourceValues)

                let tmpCatalog = targetCatalogURL.appendingPathExtension("tmp")
                try catalogData.write(to: tmpCatalog, options: .atomic)
                if FileManager.default.fileExists(atPath: targetCatalogURL.path) {
                    _ = try FileManager.default.replaceItemAt(targetCatalogURL, withItemAt: tmpCatalog)
                } else {
                    try FileManager.default.moveItem(at: tmpCatalog, to: targetCatalogURL)
                }

                let metaBytes = try JSONEncoder().encode(remoteMeta)
                try metaBytes.write(to: targetMetaURL, options: .atomic)
                return (built.catalog, built.index, actualHash)
            }.value

            self.catalog = verified.0
            self.searchIndex = verified.1
            self.currentSHA256 = verified.2
            self.source = .remote
            let result = UpdateStatus.updated(count: verified.0.cards.count)
            self.updateStatus = result
            return result
        } catch {
            if manual {
                let status = UpdateStatus.failed(error.localizedDescription)
                updateStatus = status
                return status
            } else {
                updateStatus = .idle
                return .idle
            }
        }
    }

    func resetToBundled() async {
        try? FileManager.default.removeItem(at: cachedCatalogURL)
        try? FileManager.default.removeItem(at: cachedMetaURL)
        state = .idle
        updateStatus = .idle
        await load()
    }
}

enum CatalogError: LocalizedError {
    case missingResource
    case httpStatus(Int)
    case checksumMismatch
    case invalidCatalog

    var errorDescription: String? {
        switch self {
        case .missingResource:
            String(localized: "error.catalog.missing_resource")
        case .httpStatus(let code):
            String(format: String(localized: "error.catalog.http_status_format"), locale: .current, code)
        case .checksumMismatch:
            String(localized: "error.catalog.checksum_mismatch")
        case .invalidCatalog:
            String(localized: "error.catalog.invalid")
        }
    }
}
