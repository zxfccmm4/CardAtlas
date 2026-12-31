import Foundation

enum CardSort: String, CaseIterable, Sendable, Identifiable {
    case downloads
    case latest
    case likes
    case title

    var id: String { rawValue }

    var label: String {
        switch self {
        case .downloads: String(localized: "sort.downloads")
        case .latest: String(localized: "sort.latest")
        case .likes: String(localized: "sort.likes")
        case .title: String(localized: "sort.title")
        }
    }
}

/// Filter + sort state. Same-dimension values are OR'ed, different dimensions AND'ed.
struct CardQuery: Equatable, Sendable {
    var text: String = ""
    var sources: Set<CardSource> = []
    var types: Set<CardType> = []
    var origins: Set<CardOrigin> = []
    var themeIndices: Set<Int> = []
    var regionCodes: Set<String> = []
    var networkIndices: Set<Int> = []
    var issuerSlugs: Set<String> = []
    var cleanOnly = false
    var layersOnly = false
    var featuredOnly = false
    var favoritesOnly = false
    var sort: CardSort = .downloads

    var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Number of active filter dimensions (shown as a badge on the filter button).
    var activeFilterCount: Int {
        var n = 0
        if !sources.isEmpty { n += 1 }
        if !types.isEmpty { n += 1 }
        if !origins.isEmpty { n += 1 }
        if !themeIndices.isEmpty { n += 1 }
        if !regionCodes.isEmpty { n += 1 }
        if !networkIndices.isEmpty { n += 1 }
        if !issuerSlugs.isEmpty { n += 1 }
        if cleanOnly { n += 1 }
        if layersOnly { n += 1 }
        if featuredOnly { n += 1 }
        if favoritesOnly { n += 1 }
        return n
    }

    var hasFilters: Bool { activeFilterCount > 0 }

    mutating func resetFilters() {
        sources = []; types = []; origins = []; themeIndices = []; regionCodes = []; networkIndices = []
        issuerSlugs = []; cleanOnly = false; layersOnly = false; featuredOnly = false; favoritesOnly = false
    }
}

struct QueryEngine: Sendable {
    let catalog: Catalog
    let index: SearchIndex

    init(catalog: Catalog, index: SearchIndex) {
        self.catalog = catalog
        self.index = index
    }

    /// Evaluates the query and returns card indices into `catalog.cards`.
    func evaluate(_ q: CardQuery, favoriteIDs: Set<String>) -> [Int] {
        let tokens = SearchIndex.tokens(from: q.trimmedText)
        let cards = catalog.cards
        var scored: [(index: Int, score: Int)] = []
        scored.reserveCapacity(cards.count)

        for i in cards.indices {
            let c = cards[i]
            if !q.sources.isEmpty && !q.sources.contains(c.source) { continue }
            if !q.types.isEmpty && !q.types.contains(c.type) { continue }
            if !q.origins.isEmpty {
                guard let o = c.origin, q.origins.contains(o) else { continue }
            }
            if !q.themeIndices.isEmpty && !c.themeIndices.contains(where: { q.themeIndices.contains($0) }) { continue }
            if !q.regionCodes.isEmpty {
                guard let r = c.regionCode, q.regionCodes.contains(r) else { continue }
            }
            if !q.networkIndices.isEmpty {
                guard let n = c.networkIndex, q.networkIndices.contains(n) else { continue }
            }
            if !q.issuerSlugs.isEmpty {
                guard let s = c.issuerSlug, q.issuerSlugs.contains(s) else { continue }
            }
            if q.cleanOnly && !c.hasClean { continue }
            if q.layersOnly && !c.hasLayers { continue }
            if q.featuredOnly && !c.featured { continue }
            if q.favoritesOnly && !favoriteIDs.contains(c.id) { continue }

            if tokens.isEmpty {
                scored.append((i, 0))
            } else {
                let s = index.score(for: i, tokens: tokens)
                if s > 0 { scored.append((i, s)) }
            }
        }

        let searchActive = !tokens.isEmpty
        let sort = q.sort
        let catalog = self.catalog
        scored.sort { a, b in
            if searchActive && a.score != b.score { return a.score > b.score }
            let x = cards[a.index], y = cards[b.index]
            switch sort {
            case .downloads:
                if x.downloadCount != y.downloadCount { return x.downloadCount > y.downloadCount }
                return x.publishedAt > y.publishedAt
            case .latest:
                if x.publishedAt != y.publishedAt { return x.publishedAt > y.publishedAt }
                return x.downloadCount > y.downloadCount
            case .likes:
                if x.likeCount != y.likeCount { return x.likeCount > y.likeCount }
                return x.downloadCount > y.downloadCount
            case .title:
                let cmp = catalog.displayTitle(for: x).localizedStandardCompare(catalog.displayTitle(for: y))
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return x.downloadCount > y.downloadCount
            }
        }
        return scored.map(\.index)
    }
}
