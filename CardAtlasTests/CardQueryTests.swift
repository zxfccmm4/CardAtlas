import XCTest
@testable import CardAtlas

final class CardQueryTests: XCTestCase {
    private var catalog: Catalog { SearchIndexTests.shared.0 }
    private var engine: QueryEngine { SearchIndexTests.shared.2 }

    private func cards(_ configure: (inout CardQuery) -> Void) -> [Card] {
        var q = CardQuery()
        configure(&q)
        return engine.evaluate(q, favoriteIDs: []).map { catalog.cards[$0] }
    }

    func testSourceFilter() {
        let cardart = cards { $0.sources = [.cardart] }
        XCTAssertEqual(cardart.count, 12260)
        XCTAssertTrue(cardart.allSatisfy { $0.source == .cardart })
        let cardentify = cards { $0.sources = [.cardentify] }
        XCTAssertEqual(cardentify.count, 934)
        XCTAssertTrue(cardentify.allSatisfy { $0.source == .cardentify })
    }

    func testTypeFilter() {
        let transit = cards { $0.types = [.transit] }
        XCTAssertEqual(transit.count, 2294)
        XCTAssertTrue(transit.allSatisfy { $0.type == .transit })
        let payment = cards { $0.types = [.payment] }
        XCTAssertEqual(payment.count, 9040 + 934)
        let cardartPayment = cards { $0.sources = [.cardart]; $0.types = [.payment] }
        XCTAssertEqual(cardartPayment.count, 9040)
    }

    func testOriginFilter() {
        XCTAssertEqual(cards { $0.origins = [.real] }.count, 5264 + 934)
        XCTAssertEqual(cards { $0.sources = [.cardart]; $0.origins = [.real] }.count, 5264)
        XCTAssertEqual(cards { $0.origins = [.original] }.count, 6996)
        let transitOriginal = cards { $0.types = [.transit]; $0.origins = [.original] }
        XCTAssertEqual(transitOriginal.count, 1644)
    }

    func testThemeFilter() {
        let anime = cards { $0.themeIndices = [0] }
        XCTAssertEqual(anime.count, 2785)
        XCTAssertTrue(anime.allSatisfy { $0.themeIndices.contains(0) })
    }

    func testNetworkFilter() {
        let visa = cards { $0.sources = [.cardart]; $0.networkIndices = [0] }
        XCTAssertEqual(visa.count, 2981)
        XCTAssertTrue(visa.allSatisfy { $0.networkIndex == 0 && $0.type == .payment })
        let allVisa = cards { $0.networkIndices = [0] }
        XCTAssertGreaterThan(allVisa.count, 2981)
        let mir = cards { $0.networkIndices = [20] }
        XCTAssertEqual(mir.count, 3)
        XCTAssertTrue(mir.allSatisfy { $0.source == .cardentify })
    }

    func testAttributeFilters() {
        XCTAssertEqual(cards { $0.cleanOnly = true }.count, 2455)
        XCTAssertEqual(cards { $0.layersOnly = true }.count, 2409)
        XCTAssertEqual(cards { $0.featuredOnly = true }.count, 18)
        let cleanLayers = cards { $0.cleanOnly = true; $0.layersOnly = true }
        XCTAssertTrue(cleanLayers.allSatisfy { $0.hasClean && $0.hasLayers })
    }

    func testCombinedFilters() {
        let result = cards {
            $0.types = [.payment]
            $0.origins = [.real]
            $0.networkIndices = [0]
        }
        XCTAssertGreaterThan(result.count, 0)
        XCTAssertTrue(result.allSatisfy { $0.type == .payment && $0.origin == .real && $0.networkIndex == 0 })
    }

    func testRegionAndIssuerFilter() {
        let cn = cards { $0.sources = [.cardart]; $0.regionCodes = ["CN"] }
        XCTAssertEqual(cn.count, 3395)
        let cnAll = cards { $0.regionCodes = ["CN"] }
        XCTAssertEqual(cnAll.count, 3395 + 519)
        let cmb = cards { $0.issuerSlugs = ["cmb"] }
        XCTAssertEqual(cmb.count, catalog.facets.byIssuer["cmb"])
        XCTAssertTrue(cmb.contains { $0.source == .cardart })
        XCTAssertTrue(cmb.contains { $0.source == .cardentify })
        XCTAssertTrue(cmb.allSatisfy { $0.issuerSlug == "cmb" })
    }

    func testFavoritesOnly() {
        let favIDs: Set<String> = Set(catalog.cards.prefix(5).map(\.id))
        var q = CardQuery()
        q.favoritesOnly = true
        let result = engine.evaluate(q, favoriteIDs: favIDs).map { catalog.cards[$0] }
        XCTAssertEqual(result.count, 5)
        XCTAssertTrue(result.allSatisfy { favIDs.contains($0.id) })
    }

    func testSorting() {
        let downloads = cards { $0.sort = .downloads }
        XCTAssertEqual(downloads.count, 13194)
        XCTAssertEqual(downloads.first?.title, "百夫长黑卡")
        for i in 1..<200 {
            XCTAssertGreaterThanOrEqual(downloads[i - 1].downloadCount, downloads[i].downloadCount)
        }
        let latest = cards { $0.sort = .latest }
        for i in 1..<200 {
            XCTAssertGreaterThanOrEqual(latest[i - 1].publishedAt, latest[i].publishedAt)
        }
        let likes = cards { $0.sort = .likes }
        for i in 1..<200 {
            XCTAssertGreaterThanOrEqual(likes[i - 1].likeCount, likes[i].likeCount)
        }
        let byTitle = cards { $0.sort = .title }
        for i in 1..<200 {
            let a = catalog.displayTitle(for: byTitle[i - 1])
            let b = catalog.displayTitle(for: byTitle[i])
            XCTAssertNotEqual(a.localizedStandardCompare(b), .orderedDescending, "\(a) should sort before \(b)")
        }
    }

    func testSearchAndFilterCombined() {
        let result = cards {
            $0.text = "交通"
            $0.types = [.transit]
            $0.sort = .downloads
        }
        XCTAssertGreaterThan(result.count, 0)
        XCTAssertTrue(result.allSatisfy { $0.type == .transit })
    }

    func testEmptyResult() {
        let result = cards {
            $0.types = [.id]
            $0.regionCodes = ["CN"]
            $0.networkIndices = [0]
        }
        XCTAssertTrue(result.isEmpty)
    }
}
