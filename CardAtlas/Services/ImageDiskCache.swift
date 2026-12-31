import Foundation

/// On-disk LRU cache for downloaded card images, stored under Caches/CardImages.
actor ImageDiskCache {
    struct Stats: Sendable, Equatable {
        let fileCount: Int
        let bytes: Int64
    }

    let root: URL
    let limitBytes: Int64
    private let fm = FileManager.default

    init(root: URL? = nil, limitBytes: Int64 = 512 * 1024 * 1024) {
        let base = root ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CardImages", isDirectory: true)
        self.root = base
        self.limitBytes = limitBytes
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    func fileURL(for key: ImageKey) -> URL {
        if key.source == .cardentify {
            let aid = key.assetID ?? key.cardID
            let tier = key.variant == .w480 ? ImageVariant.w640.rawValue : key.variant.rawValue
            let name = "ce-\(aid)-\(tier).webp"
            return root.appendingPathComponent("ce", isDirectory: true).appendingPathComponent(name)
        }
        let name = "\(key.cardID)-\(key.version)-\(key.variant.rawValue)\(key.clean ? "-clean" : "").webp"
        let shard = String(key.cardID.prefix(2))
        return root.appendingPathComponent(shard, isDirectory: true).appendingPathComponent(name)
    }

    func data(for key: ImageKey) -> Data? {
        let url = fileURL(for: key)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        // Touch mtime so LRU keeps recently used files.
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return data
    }

    func contains(_ key: ImageKey) -> Bool {
        fm.fileExists(atPath: fileURL(for: key).path)
    }

    func store(_ data: Data, for key: ImageKey) {
        let url = fileURL(for: key)
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        trimIfNeeded()
    }

    func totalStats() -> Stats {
        var count = 0
        var bytes: Int64 = 0
        if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator {
                if let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let size = values.fileSize {
                    count += 1
                    bytes += Int64(size)
                }
            }
        }
        return Stats(fileCount: count, bytes: bytes)
    }

    /// When over the limit, delete least-recently-modified files until 80% of the limit remains.
    func trimIfNeeded() {
        let stats = totalStats()
        guard stats.bytes > limitBytes else { return }
        let target = Int64(Double(limitBytes) * 0.8)
        var entries: [(url: URL, modified: Date, size: Int64)] = []
        if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator {
                if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]), let size = values.fileSize {
                    entries.append((url, values.contentModificationDate ?? .distantPast, Int64(size)))
                }
            }
        }
        entries.sort { $0.modified < $1.modified }
        var current = stats.bytes
        for entry in entries {
            if current <= target { break }
            try? fm.removeItem(at: entry.url)
            current -= entry.size
        }
    }

    func clear() {
        try? fm.removeItem(at: root)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    }
}
