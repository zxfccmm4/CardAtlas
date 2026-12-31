import Foundation
import Observation

/// Query state + results for one browsing surface (Explore or Search).
@MainActor
@Observable
final class ExploreModel {
    var query = CardQuery() {
        didSet { if query != oldValue { recompute() } }
    }

    private(set) var results: [Int] = []
    private(set) var resultCards: [Card] = []
    private(set) var isReady = false

    private(set) var engine: QueryEngine?
    private var lastFavorites: Set<String> = []

    var catalog: Catalog? { engine?.catalog }

    func catalogDidLoad(store: CatalogStore, userData: UserDataStore) {
        guard let catalog = store.catalog, let index = store.searchIndex else { return }
        engine = QueryEngine(catalog: catalog, index: index)
        lastFavorites = userData.favoriteIDs
        recompute()
    }

    /// Call when the favorites set changes; only recomputes if the query depends on it.
    func syncFavorites(_ ids: Set<String>) {
        guard ids != lastFavorites else { return }
        lastFavorites = ids
        if query.favoritesOnly { recompute() }
    }

    func recompute() {
        guard let engine else { return }
        let favorites = lastFavorites
        let indices = engine.evaluate(query, favoriteIDs: favorites)
        results = indices
        resultCards = indices.map { engine.catalog.cards[$0] }
        isReady = true
    }

    func resultIDs() -> [String] {
        resultCards.map(\.id)
    }

    func resetFilters() {
        var q = query
        q.resetFilters()
        q.text = ""
        query = q
    }
}
