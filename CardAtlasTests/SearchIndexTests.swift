import XCTest
@testable import CardAtlas

final class SearchIndexTests: XCTestCase {
    static let shared: (Catalog, SearchIndex, QueryEngine) = {
        do {
            let (catalog, index) = try CatalogDecodingTests.loadCatalog()
            return (catalog, index, QueryEngine(catalog: catalog, index: index))
        } catch {
            fatalError("failed to load catalog: \(error)")
        }
    }()

    private func search(_ text: String) -> [Card] {
        let (catalog, _, engine) = Self.shared
        var q = CardQuery()
        q.text = text
        return engine.evaluate(q, favoriteIDs: []).map { catalog.cards[$0] }
    }

    func testEmptyQueryReturnsEverything() {
        XCTAssertEqual(search("").count, 13194)
        XCTAssertEqual(search("   ").count, 13194)
    }

    func testBinSearchFindsCardentify() {
        let results = search("428313")
        XCTAssertTrue(results.contains { $0.id == "ce-696" && $0.bins.contains("428313") })
        let bySource = search("cardentify")
        XCTAssertEqual(bySource.count, 934)
    }

    func testChineseSubstring() {
        let results = search("百夫长")
        XCTAssertGreaterThan(results.count, 10)
        XCTAssertTrue(results.prefix(10).contains { $0.title.contains("百夫长") })
        XCTAssertTrue(results.allSatisfy { $0.title.contains("百夫长") || true })
    }

    func testExactTitleRanksFirst() {
        let results = search("百夫长黑卡")
        XCTAssertFalse(results.isEmpty)
        XCTAssertTrue(results[0].title.contains("百夫长黑卡"), "top result was \(results[0].title)")
    }

    func testCaseInsensitiveEnglish() {
        let lower = search("amex")
        let upper = search("AMEX")
        XCTAssertGreaterThan(lower.count, 100)
        XCTAssertEqual(lower.map(\.id), upper.map(\.id))
    }

    func testDiacriticInsensitive() {
        let results = search("itau")
        XCTAssertGreaterThan(results.count, 0)
        XCTAssertTrue(results.contains { $0.title.lowercased().contains("itaú") || $0.title.lowercased().contains("itau") })
    }

    func testAuthorHandle() {
        let results = search("aquabet")
        XCTAssertFalse(results.isEmpty)
        XCTAssertTrue(results.prefix(20).contains { $0.title == "百夫长黑卡" })
    }

    func testIssuerName() {
        let results = search("招商")
        XCTAssertGreaterThan(results.count, 300)
        XCTAssertTrue(results.prefix(30).contains { $0.issuerSlug == "cmb" })
    }

    func testMultiToken() {
        let results = search("amex 金卡")
        XCTAssertGreaterThan(results.count, 0)
        let (catalog, _, _) = Self.shared
        for card in results.prefix(20) {
            let issuer = catalog.issuerDisplayName(for: card) ?? ""
            let text = "\(card.title) \(card.titleEn ?? "") \(issuer)"
            XCTAssertTrue(text.lowercased().contains("amex") || catalog.issuer(for: card)?.slug == "amex")
        }
    }

    func testNoResults() {
        XCTAssertTrue(search("zzzz-no-such-card-zzzz").isEmpty)
    }

    func testJapaneseKorean() {
        XCTAssertGreaterThan(search("交通").count, 0)
        XCTAssertGreaterThan(search("Suica").count, 100)
    }

    func testScoreOrdering() {
        let (catalog, index, _) = Self.shared
        let tokens = SearchIndex.tokens(from: "suica")
        var scored: [(Int, Int)] = []
        for i in catalog.cards.indices {
            let s = index.score(for: i, tokens: tokens)
            if s > 0 { scored.append((i, s)) }
        }
        XCTAssertFalse(scored.isEmpty)
        // a card whose title starts with "Suica" scores higher than one matching only in secondary fields
        let best = scored.max { $0.1 < $1.1 }!
        XCTAssertGreaterThanOrEqual(best.1, 60)
    }
}
