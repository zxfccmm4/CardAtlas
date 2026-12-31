import Foundation

/// Pre-folded search strings, one pair per card (index-aligned with `Catalog.cards`).
struct SearchIndex: Sendable {
    private let titleFold: [String]
    private let secondaryFold: [String]

    private static let foldOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
    private static let foldLocale = Locale(identifier: "zh_Hans_CN")

    static func fold(_ s: String) -> String {
        s.folding(options: foldOptions, locale: foldLocale)
    }

    init(catalog: Catalog) {
        let cards = catalog.cards
        var titles: [String] = []
        var secondaries: [String] = []
        titles.reserveCapacity(cards.count)
        secondaries.reserveCapacity(cards.count)

        let typeBySlug = Dictionary(uniqueKeysWithValues: catalog.taxonomy.types.map { ($0.slug, $0) })
        let regionByCode = Dictionary(uniqueKeysWithValues: catalog.taxonomy.regions.map { ($0.code, $0) })
        let themes = catalog.taxonomy.themes
        let networks = catalog.taxonomy.networks
        let authors = catalog.authors

        for card in cards {
            let title = Self.fold([card.title, card.titleEn ?? ""].joined(separator: " "))
            titles.append(title)

            var parts: [String] = [card.id, card.source.rawValue]
            if let slug = card.issuerSlug, let issuer = catalog.issuers[slug] {
                parts.append(slug)
                for v in [issuer.zh, issuer.en, issuer.ja, issuer.ko, issuer.zht] { if let v { parts.append(v) } }
            }
            if let name = card.issuerName { parts.append(name) }
            if authors.indices.contains(card.authorIndex) {
                parts.append(authors[card.authorIndex].name)
                parts.append(authors[card.authorIndex].handle)
            }
            if let t = typeBySlug[card.type.rawValue] {
                for v in [t.zh, t.en, t.slug] { if let v { parts.append(v) } }
            }
            if let code = card.regionCode, let r = regionByCode[code] {
                for v in [r.code, r.zh, r.en] { if let v { parts.append(v) } }
            }
            for ti in card.themeIndices where themes.indices.contains(ti) {
                let th = themes[ti]
                parts.append(th.zh); parts.append(th.en); parts.append(th.slug)
            }
            if let ni = card.networkIndex, networks.indices.contains(ni) {
                let n = networks[ni]
                parts.append(n.slug)
                for v in [n.zh, n.en] { if let v { parts.append(v) } }
            }
            if !card.bins.isEmpty {
                parts.append(contentsOf: card.bins)
            }
            if let subtype = card.cardSubtype { parts.append(subtype) }
            if let localized = card.localizedSubtype { parts.append(localized) }
            if let level = card.cardLevel { parts.append(level) }
            if let manager = card.managerName { parts.append(manager) }
            if let imgSrc = card.imageSource { parts.append(imgSrc) }
            if card.discontinued { parts.append("discontinued"); parts.append("停发") }
            secondaries.append(Self.fold(parts.joined(separator: " ")))
        }
        self.titleFold = titles
        self.secondaryFold = secondaries
    }

    static func tokens(from text: String) -> [String] {
        let folded = fold(text)
        let separators = CharacterSet.whitespacesAndNewlines
            .union(.punctuationCharacters)
            .union(.symbols)
        return folded.components(separatedBy: separators).filter { !$0.isEmpty }
    }

    /// Relevance score for one card: 0 = no match.
    /// 100 title exact · 80 title prefix · 60 title contains · 40 secondary fields.
    func score(for cardIndex: Int, tokens: [String]) -> Int {
        guard !tokens.isEmpty, titleFold.indices.contains(cardIndex) else { return 0 }
        let title = titleFold[cardIndex]
        let secondary = secondaryFold[cardIndex]
        let joined = tokens.joined(separator: " ")

        var allInTitle = true
        for t in tokens where !title.contains(t) {
            allInTitle = false
            break
        }
        if allInTitle {
            if title == joined { return 100 }
            if title.hasPrefix(tokens[0]) { return 80 }
            return 60
        }
        for t in tokens where !secondary.contains(t) {
            return 0
        }
        return 40
    }
}
