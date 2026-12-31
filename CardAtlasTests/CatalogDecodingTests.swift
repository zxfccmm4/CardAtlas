import XCTest
@testable import CardAtlas

final class CatalogDecodingTests: XCTestCase {
    static func loadCatalog() throws -> (Catalog, SearchIndex) {
        let bundle = Bundle(for: CatalogDecodingTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "catalog", withExtension: "json"), "catalog.json missing from test bundle")
        let data = try Data(contentsOf: url)
        return try CatalogStore.buildCatalog(from: data)
    }

    func testCatalogIntegrity() throws {
        let (catalog, _) = try Self.loadCatalog()
        XCTAssertEqual(catalog.cards.count, 13194)
        XCTAssertEqual(Set(catalog.cards.map(\.id)).count, 13194)
        XCTAssertEqual(catalog.schemaVersion, 2)
        XCTAssertEqual(catalog.facets.bySource[.cardart], 12260)
        XCTAssertEqual(catalog.facets.bySource[.cardentify], 934)
        XCTAssertEqual(catalog.cardentifyCards.count, 934)

        for card in catalog.cards {
            XCTAssertTrue(CardType.ordered.contains(card.type), "unexpected type \(card.type) for \(card.id)")
            if card.source == .cardart {
                XCTAssertTrue(card.imageVersion.hasPrefix("v"), "bad image version for \(card.id)")
                XCTAssertNotNil(ImageURLBuilder.url(cardID: card.id, version: card.imageVersion, variant: .w640), card.id)
                if card.hasClean {
                    XCTAssertNotNil(ImageURLBuilder.url(cardID: card.id, version: card.imageVersion, variant: .w640, clean: true))
                    XCTAssertNotNil(ImageURLBuilder.url(cardID: card.id, version: card.imageVersion, variant: .w1536, clean: true))
                    XCTAssertNil(ImageURLBuilder.url(cardID: card.id, version: card.imageVersion, variant: .w1024, clean: true))
                }
                if card.authorIndex >= 0 {
                    XCTAssertTrue(catalog.authors.indices.contains(card.authorIndex), "bad author index for \(card.id)")
                }
            } else {
                XCTAssertTrue(card.id.hasPrefix("ce-"), "expected ce- prefix for \(card.id)")
                XCTAssertNotNil(card.assetID, "missing assetID for \(card.id)")
                XCTAssertNotNil(card.imagePath, "missing imagePath for \(card.id)")
                let urls = ImageURLBuilder.urls(for: card, variant: .w640)
                XCTAssertFalse(urls.isEmpty, "empty URLs for \(card.id)")
                XCTAssertTrue(urls[0].path.contains("/sources/cardentify/webp/w640/"), "unexpected url: \(urls[0])")
                XCTAssertNotNil(ImageURLBuilder.originalImageURL(for: card), "missing original url for \(card.id)")
                for asset in card.allImageAssets {
                    let assetURLs = ImageURLBuilder.urls(for: card, asset: asset, variant: .w1024)
                    XCTAssertFalse(assetURLs.isEmpty, "empty asset URL for \(card.id)/\(asset.assetID)")
                }
            }
            if let slug = card.issuerSlug {
                XCTAssertNotNil(catalog.issuers[slug], "missing issuer \(slug)")
            }
            if let nw = card.networkIndex {
                XCTAssertTrue(catalog.taxonomy.networks.indices.contains(nw), "bad network index for \(card.id)")
            }
            for t in card.themeIndices {
                XCTAssertTrue(catalog.taxonomy.themes.indices.contains(t), "bad theme index for \(card.id)")
            }
        }

        XCTAssertEqual(catalog.featuredCards.count, 18)
        XCTAssertEqual(catalog.facets.clean, 2455)
        XCTAssertEqual(catalog.facets.layers, 2409)
        XCTAssertEqual(catalog.facets.byType[.payment], 9040 + 934)
        XCTAssertEqual(catalog.facets.byType[.transit], 2294)
        XCTAssertEqual(catalog.facets.byOrigin[.real], 5264 + 934)
        XCTAssertEqual(catalog.facets.byOrigin[.original], 6996)
        XCTAssertEqual(catalog.latestCards.count, 24)
        XCTAssertTrue(catalog.latestCards.allSatisfy { $0.source == .cardart && $0.hasPublishDate })
        XCTAssertGreaterThan(catalog.cardentifyCards.filter { !$0.bins.isEmpty }.count, 400)
        XCTAssertEqual(catalog.cardentifyCards.filter { $0.extraImages.count > 0 }.count, 44)
        // Converted SVGs should point originalImageURL to rendered PNG, never .svg.
        let svgCards = catalog.cardentifyCards.filter { $0.svgPngPath != nil }
        XCTAssertEqual(svgCards.count, 19)
        for c in svgCards {
            XCTAssertTrue(ImageURLBuilder.originalImageURL(for: c)?.path.hasSuffix(".png") == true, c.id)
        }
    }

    func testTitlePrefixRule() throws {
        let (catalog, _) = try Self.loadCatalog()
        let prefixed = catalog.cards.filter(\.needsIssuerPrefix)
        XCTAssertEqual(prefixed.count, 4836)
        for card in prefixed.prefix(300) {
            let title = catalog.displayTitle(for: card)
            let issuer = try XCTUnwrap(catalog.issuer(for: card)).displayName
            XCTAssertTrue(title.hasPrefix(issuer + " · "), "expected issuer prefix for \(card.id): \(title)")
        }
        // issuerInTitle == "title"/"both": never prefixed (CardArt only)
        let nonPrefixed = catalog.cards.filter { $0.source == .cardart && !$0.needsIssuerPrefix && $0.issuerSlug != nil }
        XCTAssertEqual(nonPrefixed.count, 4203)
        for card in nonPrefixed.prefix(200) {
            XCTAssertEqual(catalog.displayTitle(for: card), card.title.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        // issuerName-only fallback is used as the meta name
        let nameOnly = catalog.cards.first { $0.issuerSlug == nil && $0.issuerName != nil }
        XCTAssertNotNil(nameOnly)
        if let card = nameOnly {
            XCTAssertEqual(catalog.issuerDisplayName(for: card), card.issuerName)
        }
    }

    func testCatalogUpdateDecision() {
        let current = "2026-12-19T12:12:12.755Z"
        let same = CatalogMeta(schemaVersion: 2, generatedAt: current, count: 13194, sha256: "abc", bytes: 100)
        let newer = CatalogMeta(schemaVersion: 2, generatedAt: "2026-12-25T00:00:00.000Z", count: 13500, sha256: "def", bytes: 120)
        let older = CatalogMeta(schemaVersion: 2, generatedAt: "2026-12-01T00:00:00.000Z", count: 12000, sha256: "xyz", bytes: 90)
        let badSchema = CatalogMeta(schemaVersion: 1, generatedAt: "2027-01-01T00:00:00.000Z", count: 13000, sha256: "ghi", bytes: 130)
        let sameDateDiffHash = CatalogMeta(schemaVersion: 2, generatedAt: current, count: 13194, sha256: "def", bytes: 100)

        XCTAssertFalse(CatalogStore.shouldUpdate(remote: same, currentGeneratedAt: current, currentSchemaVersion: 2, currentSHA256: "abc"))
        XCTAssertTrue(CatalogStore.shouldUpdate(remote: newer, currentGeneratedAt: current, currentSchemaVersion: 2, currentSHA256: "abc"))
        XCTAssertFalse(CatalogStore.shouldUpdate(remote: older, currentGeneratedAt: current, currentSchemaVersion: 2, currentSHA256: "abc"))
        XCTAssertFalse(CatalogStore.shouldUpdate(remote: badSchema, currentGeneratedAt: current, currentSchemaVersion: 2, currentSHA256: "abc"))
        XCTAssertTrue(CatalogStore.shouldUpdate(remote: sameDateDiffHash, currentGeneratedAt: current, currentSchemaVersion: 2, currentSHA256: "abc"))
        XCTAssertEqual(CatalogStore.sha256Hex(Data("hello".utf8)), "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
    }
}
