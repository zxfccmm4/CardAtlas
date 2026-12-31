import XCTest
@testable import CardAtlas

final class ImageDiskCacheTests: XCTestCase {
    private var root: URL!
    private var cache: ImageDiskCache!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("cardatlas-test-\(UUID().uuidString)", isDirectory: true)
        cache = ImageDiskCache(root: root, limitBytes: 10_000)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func key(_ n: Int) -> ImageKey {
        ImageKey(cardID: "card\(n)", version: "v1", variant: .w640)
    }

    func testStoreAndRead() async throws {
        let data = Data(repeating: 1, count: 1024)
        await cache.store(data, for: key(1))
        let read = await cache.data(for: key(1))
        XCTAssertEqual(read, data)
        let stats = await cache.totalStats()
        XCTAssertEqual(stats.fileCount, 1)
        XCTAssertEqual(stats.bytes, 1024)
    }

    func testLRUTrimsTo80Percent() async throws {
        let chunk = Data(repeating: 7, count: 3000)
        // 4 files = 12,000 bytes > 10,000 limit -> trim to 8,000 (keeps the 2 newest)
        for i in 1...4 {
            await cache.store(chunk, for: key(i))
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        let stats = await cache.totalStats()
        XCTAssertLessThanOrEqual(stats.bytes, 10_000)
        XCTAssertLessThanOrEqual(stats.bytes, 8_000)
        let newest = await cache.data(for: key(4))
        XCTAssertNotNil(newest)
        let oldest = await cache.data(for: key(1))
        XCTAssertNil(oldest)
    }

    func testClear() async throws {
        await cache.store(Data(repeating: 1, count: 512), for: key(1))
        await cache.clear()
        let stats = await cache.totalStats()
        XCTAssertEqual(stats.fileCount, 0)
        XCTAssertEqual(stats.bytes, 0)
    }

    func testPathDeterminism() async {
        let id = "testcard01"
        let a = await cache.fileURL(for: ImageKey(cardID: id, version: "v2", variant: .w1024, clean: true))
        let b = await cache.fileURL(for: ImageKey(cardID: id, version: "v2", variant: .w1024, clean: true))
        XCTAssertEqual(a, b)
        let expectedSuffix = "/te/testcard01-v2-w1024-clean.webp"
        XCTAssertTrue(a.path.hasSuffix(expectedSuffix), "actual path: \(a.path)")
        let other = await cache.fileURL(for: ImageKey(cardID: id, version: "v3", variant: .w1024, clean: true))
        XCTAssertNotEqual(a, other)

        let ceA = await cache.fileURL(for: ImageKey(cardID: "ce-940", version: "v1", variant: .w640, source: .cardentify, assetID: "1529", imagePath: "images/1529.png"))
        let ceB = await cache.fileURL(for: ImageKey(cardID: "ce-940", version: "v1", variant: .w640, source: .cardentify, assetID: "1530", imagePath: "images/1530.png"))
        XCTAssertTrue(ceA.path.hasSuffix("/ce/ce-1529-w640.webp"))
        XCTAssertNotEqual(ceA, ceB)
    }

    func testConcurrentAccess() async throws {
        let chunk = Data(repeating: 3, count: 100)
        let cache = self.cache!
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<50 {
                let k = ImageKey(cardID: "card\(100 + i)", version: "v1", variant: .w640)
                group.addTask {
                    await cache.store(chunk, for: k)
                    _ = await cache.data(for: k)
                }
            }
        }
        let stats = await cache.totalStats()
        XCTAssertEqual(stats.fileCount, 50)
    }
}

final class ImageURLBuilderTests: XCTestCase {
    func testVariants() {
        let url = ImageURLBuilder.url(cardID: "g5lm22n1ym", version: "v2", variant: .w640)
        XCTAssertEqual(url?.absoluteString, "https://card.2020713.xyz/img/cards/g5lm22n1ym/v2/w640.webp")
        XCTAssertEqual(ImageURLBuilder.url(cardID: "a", version: "v1", variant: .w480)?.host, "card.2020713.xyz")
        XCTAssertEqual(ImageURLBuilder.url(cardID: "a", version: "v1", variant: .w480)?.lastPathComponent, "w480.webp")
        XCTAssertEqual(ImageURLBuilder.url(cardID: "a", version: "v1", variant: .w1024)?.host, "card.2020713.xyz")
        XCTAssertEqual(ImageURLBuilder.url(cardID: "a", version: "v1", variant: .w1024)?.lastPathComponent, "w1024.webp")
        XCTAssertEqual(ImageURLBuilder.url(cardID: "a", version: "v1", variant: .w1536)?.host, "card.2020713.xyz")
        XCTAssertEqual(ImageURLBuilder.url(cardID: "a", version: "v1", variant: .w1536)?.lastPathComponent, "w1536.webp")
    }

    func testCleanVariants() {
        XCTAssertEqual(ImageURLBuilder.url(cardID: "a", version: "v1", variant: .w640, clean: true)?.lastPathComponent, "clean-w640.webp")
        XCTAssertEqual(ImageURLBuilder.url(cardID: "a", version: "v1", variant: .w1536, clean: true)?.lastPathComponent, "clean.webp")
        XCTAssertNil(ImageURLBuilder.url(cardID: "a", version: "v1", variant: .w480, clean: true))
        XCTAssertNil(ImageURLBuilder.url(cardID: "a", version: "v1", variant: .w1024, clean: true))
    }

    func testHostsFallback() {
        let urls = ImageURLBuilder.urls(cardID: "a", version: "v1", variant: .w640)
        XCTAssertEqual(urls.count, 3)
        XCTAssertEqual(urls[0].host, "card.2020713.xyz")
        XCTAssertEqual(urls[1].host, "cardart.cc")
        XCTAssertEqual(urls[2].host, "i.cardart.cc")
        let hdUrls = ImageURLBuilder.urls(cardID: "a", version: "v1", variant: .w1024)
        XCTAssertEqual(hdUrls.count, 3)
        XCTAssertEqual(hdUrls[0].host, "card.2020713.xyz")
        XCTAssertEqual(hdUrls[1].host, "cardart.cc")
        XCTAssertEqual(hdUrls[2].host, "i.cardart.cc")
        XCTAssertEqual(ImageURLBuilder.originalPNGURL(cardID: "a", version: "v1")?.host, "cardart.cc")
    }

    func testOtherURLs() {
        XCTAssertEqual(ImageURLBuilder.originalPNGURL(cardID: "a", version: "v2")?.lastPathComponent, "card.png")
        XCTAssertEqual(ImageURLBuilder.sourcePageURL(cardID: "a").absoluteString, "https://cardart.cc/c/a")
        XCTAssertEqual(ImageURLBuilder.avatarURL(path: "/img/avatars/x/y.webp")?.absoluteString, "https://cardart.cc/img/avatars/x/y.webp")
        XCTAssertNil(ImageURLBuilder.avatarURL(path: nil))
    }

    func testVariantSelection() {
        XCTAssertEqual(CardAspect.variant(forPixelWidth: 300), .w480)
        XCTAssertEqual(CardAspect.variant(forPixelWidth: 360), .w480)
        XCTAssertEqual(CardAspect.variant(forPixelWidth: 524), .w640)
        XCTAssertEqual(CardAspect.variant(forPixelWidth: 680), .w640)
        XCTAssertEqual(CardAspect.variant(forPixelWidth: 900), .w1024)
        XCTAssertEqual(CardAspect.variant(forPixelWidth: 1083), .w1024)
        XCTAssertEqual(CardAspect.variant(forPixelWidth: 1200), .w1536)
    }

    func testColumnFormula() {
        XCTAssertEqual(CardAspect.metrics(for: 393).columns, 2)
        XCTAssertEqual(CardAspect.metrics(for: 852).columns, 4)
        XCTAssertEqual(CardAspect.metrics(for: 1024).columns, 5)
        XCTAssertEqual(CardAspect.metrics(for: 1366).columns, 7)
        XCTAssertEqual(CardAspect.metrics(for: 393, accessibilitySize: true).columns, 1)
        let m = CardAspect.metrics(for: 393)
        XCTAssertEqual(m.cardWidth, (393 - 32 - 12) / 2, accuracy: 0.01)
    }
}
