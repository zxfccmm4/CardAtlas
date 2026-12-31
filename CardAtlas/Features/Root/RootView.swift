import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var showOnboarding = false

    var body: some View {
        @Bindable var appModel = app
        @Bindable var router = app.router
        ZStack(alignment: .bottom) {
            TabView(selection: $router.selectedTab) {
                Tab(AppTab.home.title, systemImage: AppTab.home.symbol, value: AppTab.home) {
                    TabNavigationHost(path: router.binding(for: .home)) {
                        HomeView()
                    }
                }

                Tab(AppTab.discover.title, systemImage: AppTab.discover.symbol, value: AppTab.discover) {
                    TabNavigationHost(path: router.binding(for: .discover)) {
                        DiscoverView()
                    }
                }

                Tab(AppTab.explore.title, systemImage: AppTab.explore.symbol, value: AppTab.explore) {
                    TabNavigationHost(path: router.binding(for: .explore)) {
                        ExploreView()
                    }
                }

                Tab(AppTab.wallet.title, systemImage: AppTab.wallet.symbol, value: AppTab.wallet) {
                    TabNavigationHost(path: router.binding(for: .wallet)) {
                        WalletCardsView(isTabRoot: true)
                    }
                }

                // Lifting .searchable onto TabView lets iOS 26/27 detach this tab into the right-side Liquid Glass orb.
                Tab(AppTab.search.title, systemImage: AppTab.search.symbol, value: AppTab.search, role: .search) {
                    TabNavigationHost(path: router.binding(for: .search)) {
                        SearchView()
                    }
                }
            }
            .tint(Theme.accent)
            .searchable(
                text: $appModel.searchText,
                isPresented: $appModel.isSearchPresented,
                prompt: "search.prompt"
            )
            .applySearchTabActivation()
            .onSubmit(of: .search) {
                let trimmed = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                app.addRecentSearch(trimmed)
                app.search.query.text = trimmed
            }

            if let toast = app.toast {
                ToastView(payload: toast)
                    .padding(.bottom, toastBottomPadding)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .bottom).combined(with: .scale(scale: 0.92)).combined(with: .opacity)
                    )
                    .zIndex(100)
            }
        }
        .animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion), value: app.toast)
        .background(Theme.bgBase.ignoresSafeArea())
        .task {
            await app.catalogStore.load()
            app.catalogDidLoad()
            if app.catalogStore.state == .loaded, !hasSeenOnboarding {
                showOnboarding = true
            }
            // Automation hook: `simctl launch ... -deeplink cardatlas://...`
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-seedDemoData"), let catalog = app.catalogStore.catalog, app.userData.favorites.isEmpty {
                for card in catalog.cards.prefix(6) {
                    app.userData.toggleFavorite(cardID: card.id, title: catalog.displayTitle(for: card))
                }
                if let album = app.userData.createAlbum(name: String(localized: "demo.album_name"), id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!) {
                    for card in catalog.cards.filter({ $0.downloadCount > 10000 }).prefix(4) {
                        app.userData.setCard(card.id, title: catalog.displayTitle(for: card), in: album, included: true)
                    }
                }
                for card in catalog.latestCards.prefix(3) {
                    app.userData.recordView(cardID: card.id, title: catalog.displayTitle(for: card))
                }
            }
            if let idx = args.firstIndex(of: "-deeplink"), idx + 1 < args.count, let url = URL(string: args[idx + 1]) {
                app.handle(url)
            }
            // Non-blocking remote catalog update check (throttled to every 6 hours).
            Task { @MainActor in
                let result = await app.catalogStore.checkForUpdatesIfNeeded()
                if case .updated(let count) = result {
                    app.catalogDidLoad()
                    app.showToast(
                        String(format: String(localized: "toast.catalog_updated_format"), locale: .current, Formatters.compact(count)),
                        symbol: "arrow.triangle.2.circlepath"
                    )
                }
            }
        }
        .onChange(of: app.userData.favoriteIDs) { _, ids in
            app.explore.syncFavorites(ids)
            app.search.syncFavorites(ids)
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView(dataDate: app.catalogStore.catalog?.dataDate ?? "") {
                hasSeenOnboarding = true
                showOnboarding = false
            }
        }
    }

    private var toastBottomPadding: CGFloat {
        if #available(iOS 26.0, *) {
            return app.router.isOnPushedFullScreenRoute ? 86 : 92
        }
        return app.router.isOnPushedFullScreenRoute ? 76 : 68
    }
}

private extension View {
    @ViewBuilder
    func applySearchTabActivation() -> some View {
        if #available(iOS 26.0, *) {
            self.tabViewSearchActivation(.searchTabSelection)
        } else {
            self
        }
    }
}

/// Gives each tab its own NavigationStack and isolated zoom-transition Namespace so identical
/// card IDs shown across different tabs never collide.
private struct TabNavigationHost<Root: View>: View {
    @Binding var path: [Route]
    @Namespace private var tabNamespace
    @ViewBuilder var root: () -> Root

    var body: some View {
        NavigationStack(path: $path) {
            root()
                .withAppRoutes()
        }
        .environment(\.cardNamespace, tabNamespace)
    }
}

// MARK: - Navigation destinations

private struct AppRoutesModifier: ViewModifier {
    @Environment(\.cardNamespace) private var namespace
    @Namespace private var fallbackNamespace

    func body(content: Content) -> some View {
        let ns = namespace ?? fallbackNamespace
        content.navigationDestination(for: Route.self) { route in
            switch route {
            case .card(let id, let contextID, let sourceID):
                CardDetailView(cardID: id, contextID: contextID, sourceID: sourceID, namespace: ns)
            case .author(let index):
                AuthorView(authorIndex: index, namespace: ns)
            case .album(let id, let sourceID):
                AlbumDetailView(albumID: id, sourceID: sourceID, namespace: ns)
            case .favorites:
                FavoritesView()
            case .settings:
                SettingsView()
            case .gyroscopeSettings:
                GyroscopeSettingsView()
            case .about:
                AboutView()
            case .walletCards:
                WalletCardsView()
            case .walletCard(let card, let sourceID):
                WalletCardDetailView(card: card, sourceID: sourceID, namespace: ns)
            case .walletAccess:
                WalletAccessView()
            }
        }
    }
}

extension View {
    func withAppRoutes() -> some View { modifier(AppRoutesModifier()) }
}

// MARK: - Shared view helpers

/// Page loading / error wrapper used by tab roots with smooth cross-fade into content.
struct CatalogGate<Content: View>: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder var content: (Catalog) -> Content

    var body: some View {
        ZStack {
            if let catalog = app.catalogStore.catalog {
                content(catalog)
                    .transition(.opacity)
            } else if case .failed(let message) = app.catalogStore.state {
                EmptyStateView(systemImage: "exclamationmark.triangle", title: String(localized: "catalog.load_failed.title"), message: message) {
                    Button("common.retry") {
                        Task {
                            await app.catalogStore.load()
                            app.catalogDidLoad()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.bgBase.ignoresSafeArea())
                .transition(.opacity)
            } else {
                LoadingView(
                    title: String(localized: "loading.catalog.title"),
                    subtitle: String(format: String(localized: "loading.catalog.subtitle_format"), locale: .current, (13_194).formatted(.number.locale(.current))),
                    style: .catalog
                )
                .transition(.opacity)
            }
        }
        .animation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion), value: app.catalogStore.state == .loaded)
    }
}
