import Foundation

// MARK: - Locale-aware taxonomy lookup

enum AppLocale {
    static var languageCode: String {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
        if preferred.hasPrefix("zh-hant") || preferred.hasPrefix("zh-tw") || preferred.hasPrefix("zh-hk") || preferred.hasPrefix("zh-mo") {
            return "zht"
        }
        if preferred.hasPrefix("zh") { return "zh" }
        if preferred.hasPrefix("ja") { return "ja" }
        if preferred.hasPrefix("ko") { return "ko" }
        return "en"
    }

    static var prefersChinese: Bool {
        let code = languageCode
        return code == "zh" || code == "zht"
    }

    static func pick(zh: String?, en: String?, ja: String?, ko: String?, zht: String?, fallback: String) -> String {
        let ordered: [String?]
        switch languageCode {
        case "zht": ordered = [zht, zh, en, ja, ko]
        case "zh": ordered = [zh, zht, en, ja, ko]
        case "ja": ordered = [ja, en, zh, zht, ko]
        case "ko": ordered = [ko, en, zh, zht, ja]
        default: ordered = [en, zh, zht, ja, ko]
        }
        for candidate in ordered {
            if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return fallback
    }
}

// MARK: - Taxonomy types (decoded straight from catalog.json)

struct TypeInfo: Codable, Hashable, Sendable {
    let slug: String
    let zh: String?
    let en: String?
    let ja: String?
    let ko: String?
    let zht: String?
    let icon: String?

    var displayName: String {
        AppLocale.pick(zh: zh, en: en, ja: ja, ko: ko, zht: zht, fallback: slug)
    }
}

struct ThemeInfo: Codable, Hashable, Sendable {
    let slug: String
    let zh: String
    let en: String

    var displayName: String {
        let key = "theme.\(slug)"
        let fallback = AppLocale.prefersChinese ? zh : en
        let localized = Bundle.main.localizedString(forKey: key, value: fallback, table: nil)
        return localized == key ? fallback : localized
    }
}

struct RegionInfo: Codable, Hashable, Sendable {
    let code: String
    let zh: String?
    let en: String?
    let ja: String?
    let ko: String?
    let zht: String?
    let continent: String?

    var displayName: String {
        AppLocale.pick(zh: zh, en: en, ja: ja, ko: ko, zht: zht, fallback: code)
    }
}

/// Shared shape for issuers and networks: slug + localized names.
struct NamedItem: Codable, Hashable, Sendable {
    let slug: String
    let zh: String?
    let en: String?
    let ja: String?
    let ko: String?
    let zht: String?

    var displayName: String {
        AppLocale.pick(zh: zh, en: en, ja: ja, ko: ko, zht: zht, fallback: slug)
    }
}

struct Author: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let name: String
    let handle: String
    let image: String?
}

struct Taxonomy: Codable, Sendable {
    let types: [TypeInfo]
    let themes: [ThemeInfo]
    let regions: [RegionInfo]
    let networks: [NamedItem]
}

// MARK: - Catalog file (on-disk compact schema)

struct CatalogMeta: Codable, Sendable, Equatable {
    let schemaVersion: Int
    let generatedAt: String
    let count: Int
    let sha256: String
    let bytes: Int
}

struct CatalogFile: Decodable, Sendable {
    let schemaVersion: Int
    let generatedAt: String
    let count: Int
    let taxonomy: Taxonomy
    let issuers: [NamedItem]
    let authors: [Author]
    let cards: [Card]
}

// MARK: - In-memory catalog

struct Catalog: Sendable {
    let schemaVersion: Int
    let generatedAt: String
    let dataDate: String
    let cards: [Card]
    let byID: [String: Int]
    let issuers: [String: NamedItem]
    let authors: [Author]
    let taxonomy: Taxonomy
    let facets: Facets
    /// Featured (精选) cards, downloads desc.
    let featuredCards: [Card]
    /// Newest 24 cards by publish date (used for the "最新上架" shelf + context).
    let latestCards: [Card]
    /// Cardentify cards (prioritizing high-quality cards with BIN metadata).
    let cardentifyCards: [Card]
    /// Number of cards per author index.
    let authorCardCounts: [Int]
    /// All card ids in catalog order (used by Wander random picking).
    let allIDs: [String]

    private let typeBySlug: [String: TypeInfo]
    private let regionByCode: [String: RegionInfo]
    private let authorIndexByID: [String: Int]

    init(file: CatalogFile) {
        self.schemaVersion = file.schemaVersion
        self.generatedAt = file.generatedAt
        self.dataDate = String(file.generatedAt.prefix(10))
        self.cards = file.cards
        self.authors = file.authors
        self.taxonomy = file.taxonomy

        var byID: [String: Int] = [:]
        byID.reserveCapacity(file.cards.count)
        for (i, card) in file.cards.enumerated() { byID[card.id] = i }
        self.byID = byID

        var issuers: [String: NamedItem] = [:]
        for item in file.issuers { issuers[item.slug] = item }
        self.issuers = issuers

        self.typeBySlug = Dictionary(uniqueKeysWithValues: file.taxonomy.types.map { ($0.slug, $0) })
        self.regionByCode = Dictionary(uniqueKeysWithValues: file.taxonomy.regions.map { ($0.code, $0) })
        self.authorIndexByID = Dictionary(uniqueKeysWithValues: file.authors.enumerated().map { ($0.element.id, $0.offset) })
        self.facets = Self.computeFacets(file.cards)
        self.featuredCards = file.cards.filter(\.featured).sorted { $0.downloadCount > $1.downloadCount }
        self.latestCards = file.cards
            .filter(\.hasPublishDate)
            .sorted { $0.publishedAt > $1.publishedAt }
            .prefix(24)
            .map { $0 }
        self.cardentifyCards = file.cards
            .filter { $0.source == .cardentify }
            .sorted { a, b in
                let aScore = (a.lowQuality ? 0 : 4) + (a.bins.isEmpty ? 0 : 2) + (a.extraImages.isEmpty ? 0 : 1)
                let bScore = (b.lowQuality ? 0 : 4) + (b.bins.isEmpty ? 0 : 2) + (b.extraImages.isEmpty ? 0 : 1)
                if aScore != bScore { return aScore > bScore }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
        var counts = [Int](repeating: 0, count: file.authors.count)
        for card in file.cards where counts.indices.contains(card.authorIndex) { counts[card.authorIndex] += 1 }
        self.authorCardCounts = counts
        self.allIDs = file.cards.map(\.id)
    }

    static func computeFacets(_ cards: [Card]) -> Facets {
        var bySource: [CardSource: Int] = [:]
        var byType: [CardType: Int] = [:]
        var byTheme: [Int: Int] = [:]
        var byOrigin: [CardOrigin: Int] = [:]
        var byRegion: [String: Int] = [:]
        var byNetwork: [Int: Int] = [:]
        var byIssuer: [String: Int] = [:]
        var clean = 0, layers = 0, featured = 0
        for card in cards {
            bySource[card.source, default: 0] += 1
            byType[card.type, default: 0] += 1
            for t in card.themeIndices { byTheme[t, default: 0] += 1 }
            if let o = card.origin { byOrigin[o, default: 0] += 1 }
            if let r = card.regionCode { byRegion[r, default: 0] += 1 }
            if let n = card.networkIndex { byNetwork[n, default: 0] += 1 }
            if let s = card.issuerSlug { byIssuer[s, default: 0] += 1 }
            if card.hasClean { clean += 1 }
            if card.hasLayers { layers += 1 }
            if card.featured { featured += 1 }
        }
        return Facets(total: cards.count, bySource: bySource, byType: byType, byTheme: byTheme, byOrigin: byOrigin,
                      byRegion: byRegion, byNetwork: byNetwork, byIssuer: byIssuer,
                      clean: clean, layers: layers, featured: featured)
    }

    // MARK: Lookups

    var count: Int { cards.count }

    func card(_ id: String) -> Card? {
        guard let idx = byID[id] else { return nil }
        return cards[idx]
    }

    func index(of id: String) -> Int? { byID[id] }

    func issuer(for card: Card) -> NamedItem? {
        card.issuerSlug.flatMap { issuers[$0] }
    }

    /// Issuer shown in meta rows: localized structured issuer, else free-text issuerName.
    func issuerDisplayName(for card: Card) -> String? {
        if let issuer = issuer(for: card) { return issuer.displayName }
        let name = card.issuerName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? nil : name
    }

    /// Title shown in grids and detail. Mirrors cardart.cc: when `issuerInTitle`
    /// is absent and a structured issuer exists, the issuer name is prefixed.
    func displayTitle(for card: Card) -> String {
        let trimmedZh = card.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEn = card.titleEn?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawTitle: String
        if AppLocale.prefersChinese {
            rawTitle = trimmedZh.isEmpty ? trimmedEn : trimmedZh
        } else {
            rawTitle = trimmedEn.isEmpty ? trimmedZh : trimmedEn
        }
        let base = rawTitle.isEmpty ? String(localized: "card.untitled") : rawTitle
        if card.needsIssuerPrefix, let issuer = issuer(for: card) {
            return "\(issuer.displayName) · \(base)"
        }
        return base
    }

    /// Secondary title shown under the main heading when both localized variants exist and differ.
    func alternateTitle(for card: Card) -> String? {
        let trimmedZh = card.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEn = card.titleEn?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedZh.isEmpty, !trimmedEn.isEmpty, trimmedZh != trimmedEn else { return nil }
        return AppLocale.prefersChinese ? trimmedEn : trimmedZh
    }

    func typeName(_ type: CardType) -> String {
        typeBySlug[type.rawValue]?.displayName ?? type.rawValue
    }

    func compactTypeName(_ type: CardType) -> String {
        switch type {
        case .payment: String(localized: "card_type.payment.compact")
        case .emoney: String(localized: "card_type.emoney.compact")
        case .id: String(localized: "card_type.id.compact")
        default: typeName(type)
        }
    }

    func regionName(_ code: String?) -> String? {
        guard let code else { return nil }
        return regionByCode[code]?.displayName ?? code
    }

    func themeName(_ index: Int) -> String? {
        guard taxonomy.themes.indices.contains(index) else { return nil }
        return taxonomy.themes[index].displayName
    }

    func networkName(_ index: Int?) -> String? {
        guard let index, taxonomy.networks.indices.contains(index) else { return nil }
        return taxonomy.networks[index].displayName
    }

    func author(for card: Card) -> Author? {
        guard authors.indices.contains(card.authorIndex) else { return nil }
        return authors[card.authorIndex]
    }

    func author(forIndex index: Int) -> Author? {
        guard authors.indices.contains(index) else { return nil }
        return authors[index]
    }

    /// Indices of all cards by an author, ordered by downloads.
    func cardIndices(byAuthor index: Int) -> [Int] {
        var result: [Int] = []
        for (i, card) in cards.enumerated() where card.authorIndex == index { result.append(i) }
        result.sort { cards[$0].downloadCount > cards[$1].downloadCount }
        return result
    }

    /// Cards sharing a theme / issuer / region with the given card, ranked by downloads.
    func similar(to card: Card, limit: Int = 8) -> [Card] {
        var scored: [(Int, Int)] = []
        let themes = Set(card.themeIndices)
        for (i, other) in cards.enumerated() where other.id != card.id {
            var score = 0
            if !themes.isEmpty, other.themeIndices.contains(where: { themes.contains($0) }) { score += 2 }
            if let isl = card.issuerSlug, other.issuerSlug == isl { score += 2 }
            if let rg = card.regionCode, other.regionCode == rg { score += 1 }
            if other.type == card.type { score += 1 }
            if score >= 2 { scored.append((i, score)) }
        }
        scored.sort { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            let x = cards[a.0], y = cards[b.0]
            if x.downloadCount != y.downloadCount { return x.downloadCount > y.downloadCount }
            return x.publishedAt > y.publishedAt
        }
        return scored.prefix(limit).map { cards[$0.0] }
    }
}

struct Facets: Sendable {
    let total: Int
    let bySource: [CardSource: Int]
    let byType: [CardType: Int]
    let byTheme: [Int: Int]
    let byOrigin: [CardOrigin: Int]
    let byRegion: [String: Int]
    let byNetwork: [Int: Int]
    let byIssuer: [String: Int]
    let clean: Int
    let layers: Int
    let featured: Int
}
