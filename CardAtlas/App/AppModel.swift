import SwiftUI
import UIKit
import Observation

@MainActor
@Observable
final class AppModel {
    let catalogStore = CatalogStore()
    let userData: UserDataStore
    let router = AppRouter()
    let explore = ExploreModel()
    let search = ExploreModel()

    var toast: ToastPayload?
    var searchText: String = ""
    var isSearchPresented: Bool = false
    var recentSearches: [String] = UserDefaults.standard.stringArray(forKey: "recentSearches") ?? []
    /// Held in-memory on AppModel so runtime toggles always apply immediately across Home and Settings,
    /// even if a launch argument set a volatile UserDefaults value.
    var homeScrollAxis: HomeScrollAxis = {
        let raw = UserDefaults.standard.string(forKey: HomeScrollAxis.storageKey) ?? ""
        return HomeScrollAxis(rawValue: raw) ?? .vertical
    }()
    private var toastTask: Task<Void, Never>?

    func setHomeScrollAxis(_ axis: HomeScrollAxis) {
        homeScrollAxis = axis
        UserDefaults.standard.set(axis.rawValue, forKey: HomeScrollAxis.storageKey)
    }

    init(userData: UserDataStore? = nil) {
        self.userData = userData ?? UserDataStore()
    }

    func bootstrap() {
        // Catalog loading is kicked off from RootView's .task (async).
    }

    func catalogDidLoad() {
        explore.catalogDidLoad(store: catalogStore, userData: userData)
        search.catalogDidLoad(store: catalogStore, userData: userData)
    }

    // MARK: Card menu actions

    func handleMenu(_ action: CardMenuAction, card: Card, setAlbumTarget: @escaping (Card) -> Void) {
        switch action {
        case .toggleFavorite:
            let title = catalogStore.catalog?.displayTitle(for: card) ?? card.title
            let isFav = userData.toggleFavorite(cardID: card.id, title: title)
            Haptics.favorite(isFavorited: isFav)
            showToast(String(localized: isFav ? "toast.favorited" : "toast.unfavorited"), symbol: isFav ? "heart.fill" : "heart.slash")
        case .addToAlbum:
            Haptics.selection()
            setAlbumTarget(card)
        case .copyTitle:
            if let catalog = catalogStore.catalog {
                Haptics.impact(.light, intensity: 0.7)
                CardActions.copyTitle(card, catalog: catalog)
                showToast(String(localized: "toast.title_copied"), symbol: "doc.on.doc")
            }
        }
    }

    func showToast(_ text: String, symbol: String? = nil, isDestructive: Bool = false) {
        toast = ToastPayload(message: text, symbol: symbol, isDestructive: isDestructive)
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    // MARK: Navigation helpers

    func openCard(_ id: String, siblings: [String]? = nil, sourceID: String? = nil) {
        router.openCard(id, siblings: siblings, sourceID: sourceID)
    }

    /// Switch to the Explore tab with a fresh query preset.
    func openExplore(_ configure: (inout CardQuery) -> Void) {
        var q = CardQuery()
        configure(&q)
        explore.query = q
        router.setPath([], for: .explore)
        router.selectedTab = .explore
    }

    func openSearch(prefill: String? = nil, autoFocus: Bool = true) {
        if let prefill {
            searchText = prefill
            search.query.text = prefill
        }
        router.setPath([], for: .search)
        router.selectedTab = .search
        if autoFocus {
            router.searchFocusRequest += 1
            isSearchPresented = true
        }
    }

    func addRecentSearch(_ term: String) {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var list = recentSearches.filter { $0 != t }
        list.insert(t, at: 0)
        if list.count > 8 { list = Array(list.prefix(8)) }
        UserDefaults.standard.set(list, forKey: "recentSearches")
        recentSearches = list
    }

    func clearRecentSearches() {
        UserDefaults.standard.removeObject(forKey: "recentSearches")
        recentSearches = []
    }

    // MARK: Deep links (cardatlas://...)

    func handle(_ url: URL) {
        guard url.scheme == "cardatlas" else { return }
        let host = url.host ?? ""
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var q: [String: String] = [:]
        for item in comps?.queryItems ?? [] { q[item.name] = item.value ?? "" }

        switch host {
        case "card":
            guard let id = url.pathComponents.dropFirst().first, catalogStore.catalog?.card(id) != nil else { return }
            var req = DetailDebugRequest()
            if let m = q["mode"] { req.mode = m == "wallet" ? .wallet : .show }
            if let e = q["effect"], let eff = CardEffect(rawValue: e) { req.effect = eff }
            if let c = q["clean"] { req.clean = (c == "1" || c == "true") }
            if let s = q["sheet"] { req.sheet = DetailDebugRequest.Sheet(rawValue: s) }
            if let a = q["action"] { req.action = DetailDebugRequest.Action(rawValue: a) }
            if let t = q["tilt"] {
                let parts = t.split(separator: ",").compactMap { Double($0) }
                if parts.count == 2 { req.tilt = CGSize(width: parts[0], height: parts[1]) }
            }
            router.pendingDetailRequest = req.isEmpty ? nil : req
            router.selectedTab = .discover
            router.setPath([], for: .discover)
            if q["stack"] == "1", let catalog = catalogStore.catalog, let idx = catalog.index(of: id) {
                var ids = [id]
                if idx + 1 < catalog.cards.count { ids.append(catalog.cards[idx + 1].id) }
                if idx + 2 < catalog.cards.count { ids.append(catalog.cards[idx + 2].id) }
                openCard(id, siblings: ids)
            } else {
                openCard(id)
            }
        case "find":
            openExplore { query in
                if let src = q["source"], let source = CardSource(rawValue: src) { query.sources = [source] }
                if let t = q["type"] { query.types = [CardType(raw: t)] }
                if let th = q["theme"], let idx = catalogStore.catalog?.taxonomy.themes.firstIndex(where: { $0.slug == th }) {
                    query.themeIndices = [idx]
                }
                if let s = q["sort"], let sort = CardSort(rawValue: s) { query.sort = sort }
            }
        case "search":
            openSearch(prefill: q["q"], autoFocus: false)
        case "settings":
            router.selectedTab = .discover
            router.setPath([], for: .discover)
            if q["page"] == "gyro" {
                router.setPath([.settings, .gyroscopeSettings], for: .discover)
            } else {
                router.push(.settings)
            }
        case "wander":
            router.selectedTab = .discover
            router.setPath([], for: .discover)
            router.presentWander = true
        case "favorites":
            router.favoritesSegment = q["segment"]
            router.selectedTab = .discover
            router.setPath([.favorites], for: .discover)
        case "album":
            guard let raw = url.pathComponents.dropFirst().first, let id = UUID(uuidString: raw) else { return }
            router.selectedTab = .discover
            router.setPath([.favorites, .album(id: id)], for: .discover)
        case "home":
            router.selectedTab = .home
            router.setPath([], for: .home)
            if let deckParam = q["deck"], !deckParam.isEmpty {
                router.homeDeckRequest = deckParam
            }
            if let idxStr = q["index"], let idx = Int(idxStr) {
                router.homeCardIndexRequest = idx
            }
            if q["jump"] == "1" || q["jump"] == "true" {
                router.homeQuickJumpRequest = true
            }
        case "discover":
            router.selectedTab = .discover
            router.setPath([], for: .discover)
            router.discoverScrollTarget = q["scroll"]
        case "explore":
            router.selectedTab = .explore
        case "wallet":
            router.selectedTab = .wallet
            if q["page"] == "access" {
                router.setPath([.walletAccess], for: .wallet)
            } else {
                router.setPath([], for: .wallet)
            }
        default:
            break
        }
    }
}
