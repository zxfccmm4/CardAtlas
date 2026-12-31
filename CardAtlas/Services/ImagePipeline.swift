import UIKit

/// Two-tier image pipeline: memory cache -> disk cache -> network (with host fallback).
/// Deduplicates in-flight requests, gates network concurrency and supports low-priority prefetch.
actor ImagePipeline {
    static let shared = ImagePipeline()

    nonisolated let memory: MemoryImageCache
    nonisolated let disk: ImageDiskCache

    private let session: URLSession
    private let maxConcurrent: Int
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var inFlight: [ImageKey: Task<UIImage?, Never>] = [:]
    private var missing: Set<ImageKey> = []
    private var prefetchQueue: [ImageKey] = []
    private var prefetchRunning = false

    init(memory: MemoryImageCache = MemoryImageCache(),
         disk: ImageDiskCache = ImageDiskCache(),
         maxConcurrent: Int = 6) {
        self.memory = memory
        self.disk = disk
        self.maxConcurrent = maxConcurrent
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        config.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 64 * 1024 * 1024)
        config.requestCachePolicy = .useProtocolCachePolicy
        self.session = URLSession(configuration: config)
    }

    nonisolated func cachedImage(for key: ImageKey) -> UIImage? {
        memory.image(for: key)
    }

    /// Returns a downsampled image for the key, loading from disk or network as needed.
    func image(for key: ImageKey) async -> UIImage? {
        if let cached = memory.image(for: key) { return cached }
        if missing.contains(key) { return nil }
        if let task = inFlight[key] { return await task.value }
        let task = Task<UIImage?, Never> { [weak self] in
            guard let self else { return nil }
            return await self.load(key)
        }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    private func load(_ key: ImageKey) async -> UIImage? {
        if let cached = memory.image(for: key) { return cached }
        if let data = await disk.data(for: key),
           let img = ImageDecoder.downsample(data: data, maxPixel: key.variant.pixelWidth) {
            memory.insert(img, for: key)
            return img
        }
        let urls = ImageURLBuilder.urls(
            source: key.source,
            cardID: key.cardID,
            version: key.version,
            assetID: key.assetID,
            imagePath: key.imagePath,
            svgPngPath: key.svgPngPath,
            variant: key.variant,
            clean: key.clean
        )
        var sawNotFound = false
        for url in urls {
            await acquire()
            let result = await fetchData(url)
            release()
            if result.status == 404 || result.status == 410 {
                sawNotFound = true
                continue
            }
            guard result.status == 200, let data = result.data,
                  let img = ImageDecoder.downsample(data: data, maxPixel: key.variant.pixelWidth) else {
                continue
            }
            memory.insert(img, for: key)
            await disk.store(data, for: key)
            return img
        }
        // Only mark missing when every configured host confirmed 404/410 (lets primary mirror host omit larger variants).
        if sawNotFound && !urls.isEmpty {
            missing.insert(key)
        }
        return nil
    }

    private func fetchData(_ url: URL) async -> (data: Data?, status: Int) {
        var lastStatus = 0
        for attempt in 0..<2 {
            do {
                let (data, response) = try await session.data(from: url)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 200 { return (data, 200) }
                if status == 404 || status == 410 { return (nil, status) }
                lastStatus = status
            } catch {
                lastStatus = 0
            }
            if attempt == 0 {
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        return (nil, lastStatus)
    }

    // MARK: Concurrency gate

    private func acquire() async {
        if active < maxConcurrent {
            active += 1
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            waiters.append(continuation)
        }
    }

    private func release() {
        if waiters.isEmpty {
            active = max(0, active - 1)
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }

    // MARK: Prefetch

    func prefetch(_ keys: [ImageKey]) {
        for key in keys {
            if memory.image(for: key) != nil || missing.contains(key) || inFlight[key] != nil { continue }
            if !prefetchQueue.contains(key) { prefetchQueue.append(key) }
        }
        if !prefetchRunning && !prefetchQueue.isEmpty {
            prefetchRunning = true
            Task { await self.drainPrefetch() }
        }
    }

    func cancelPrefetch() {
        prefetchQueue.removeAll()
    }

    private func drainPrefetch() async {
        while !prefetchQueue.isEmpty {
            let key = prefetchQueue.removeFirst()
            _ = await image(for: key)
        }
        prefetchRunning = false
    }

    // MARK: Cache management

    func cacheStats() async -> ImageDiskCache.Stats {
        await disk.totalStats()
    }

    func clearDiskCache() async {
        await disk.clear()
    }

    func trimDiskCache() async {
        await disk.trimIfNeeded()
    }

    func clearMemoryCache() {
        memory.removeAll()
    }

    func resetMissing() {
        missing.removeAll()
    }
}
