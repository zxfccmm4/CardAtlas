import SwiftUI
import Observation

enum AppTab: Hashable, CaseIterable, Identifiable {
    case home, discover, explore, wallet, search

    var id: Self { self }

    var title: String {
        switch self {
        case .home: String(localized: "tab.home")
        case .discover: String(localized: "tab.discover")
        case .explore: String(localized: "tab.explore")
        case .wallet: String(localized: "tab.wallet")
        case .search: String(localized: "tab.search")
        }
    }

    var symbol: String {
        switch self {
        case .home: "rectangle.stack"
        case .discover: "sparkles"
        case .explore: "square.grid.2x2"
        case .wallet: "wallet.pass"
        case .search: "magnifyingglass"
        }
    }
}

enum Route: Hashable {
    case card(id: String, contextID: UUID?, sourceID: String?)
    case author(index: Int)
    case album(id: UUID, sourceID: String? = nil)
    case favorites
    case settings
    case gyroscopeSettings
    case about
    case walletCards
    case walletCard(card: WalletCard, sourceID: String? = nil)
    case walletAccess
}

/// Automation hooks passed through `cardatlas://card/<id>?mode=wallet&effect=holo&sheet=original&action=save`.
struct DetailDebugRequest: Equatable {
    enum Sheet: String { case original, immersive }
    enum Action: String { case favorite, save, share, album }

    var mode: DetailMode?
    var effect: CardEffect?
    var clean: Bool?
    var sheet: Sheet?
    var action: Action?
    var tilt: CGSize?

    var isEmpty: Bool {
        mode == nil && effect == nil && clean == nil && sheet == nil && action == nil && tilt == nil
    }
}

@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .home
    var presentWander = false
    var pendingDetailRequest: DetailDebugRequest?
    var favoritesSegment: String?
    var discoverScrollTarget: String?
    var homeDeckRequest: String?
    var homeCardIndexRequest: Int?
    var homeQuickJumpRequest: Bool = false
    var searchFocusRequest: Int = 0
    var homePath: [Route] = []
    var discoverPath: [Route] = []
    var explorePath: [Route] = []
    var walletPath: [Route] = []
    var searchPath: [Route] = []

    private var contexts: [UUID: [String]] = [:]
    private var contextOrder: [UUID] = []
    private let contextLimit = 60

    func path(for tab: AppTab) -> [Route] {
        switch tab {
        case .home: return homePath
        case .discover: return discoverPath
        case .explore: return explorePath
        case .wallet: return walletPath
        case .search: return searchPath
        }
    }

    func setPath(_ path: [Route], for tab: AppTab) {
        switch tab {
        case .home: homePath = path
        case .discover: discoverPath = path
        case .explore: explorePath = path
        case .wallet: walletPath = path
        case .search: searchPath = path
        }
    }

    func binding(for tab: AppTab) -> Binding<[Route]> {
        Binding(get: { self.path(for: tab) }, set: { self.setPath($0, for: tab) })
    }

    func push(_ route: Route) {
        switch selectedTab {
        case .home: homePath.append(route)
        case .discover: discoverPath.append(route)
        case .explore: explorePath.append(route)
        case .wallet: walletPath.append(route)
        case .search: searchPath.append(route)
        }
    }

    /// Push a card detail route, remembering the sibling list and unique transition source ID.
    func openCard(_ id: String, siblings: [String]? = nil, sourceID: String? = nil) {
        let list = (siblings?.isEmpty == false) ? siblings! : [id]
        var contextID: UUID?
        if list.count > 1 {
            let cid = UUID()
            storeContext(list, for: cid)
            contextID = cid
        }
        push(.card(id: id, contextID: contextID, sourceID: sourceID))
    }

    private func storeContext(_ list: [String], for id: UUID) {
        contexts[id] = list
        contextOrder.append(id)
        while contextOrder.count > contextLimit {
            let old = contextOrder.removeFirst()
            contexts[old] = nil
        }
    }

    func siblings(for contextID: UUID?) -> [String] {
        guard let contextID, let list = contexts[contextID] else { return [] }
        return list
    }

    func popToRoot(for tab: AppTab? = nil) {
        setPath([], for: tab ?? selectedTab)
    }

    func popLast() {
        var current = path(for: selectedTab)
        guard !current.isEmpty else { return }
        current.removeLast()
        setPath(current, for: selectedTab)
    }

    /// True when the active tab stack is showing a detail view that hides the tab bar.
    var isOnPushedFullScreenRoute: Bool {
        guard let top = path(for: selectedTab).last else { return false }
        switch top {
        case .card, .favorites, .settings, .gyroscopeSettings, .about, .walletCards, .walletCard, .walletAccess: return true
        default: return false
        }
    }
}
