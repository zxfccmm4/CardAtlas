import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.cardNamespace) private var namespace
    @Namespace private var fallbackNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showFilter = false
    @State private var albumTarget: Card?
    @State private var didAppear = false

    private static var suggestions: [String] {
        [
            String(localized: "search.suggestion.centurion"),
            "Amex",
            String(localized: "search.suggestion.transit"),
            String(localized: "search.suggestion.anime"),
            String(localized: "search.suggestion.amex_name"),
            "Suica",
        ]
    }

    var body: some View {
        CatalogGate { catalog in
            @Bindable var model = app.search
            content(catalog, model)
                .background(Theme.bgBase.ignoresSafeArea())
                .navigationTitle("tab.search")
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        FilterToolbarButton(activeCount: model.query.activeFilterCount) {
                            showFilter = true
                        }
                    }
                }
                .sheet(isPresented: $showFilter) {
                    FilterSheetView(query: $model.query, catalog: catalog)
                }
                .sheet(item: $albumTarget) { card in
                    AddToAlbumSheet(card: card)
                }
                .task(id: app.searchText) {
                    let trimmed = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        if didAppear { app.search.query.text = "" }
                        return
                    }
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    guard !Task.isCancelled else { return }
                    app.search.query.text = trimmed
                }
                .onAppear {
                    model.syncFavorites(app.userData.favoriteIDs)
                    if app.searchText.isEmpty, !model.query.text.isEmpty {
                        app.searchText = model.query.text
                    }
                    didAppear = true
                }
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ catalog: Catalog, _ model: ExploreModel) -> some View {
        let trimmed = app.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        ZStack {
            if trimmed.isEmpty {
                idleContent(catalog)
                    .transition(.opacity)
            } else if model.resultCards.isEmpty {
                ScrollView {
                    EmptyStateView(
                        systemImage: "magnifyingglass",
                        title: String(format: String(localized: "search.empty.title_format"), locale: .current, trimmed),
                        message: String(localized: "search.empty.message")
                    ) {
                        VStack(spacing: 12) {
                            FlowLayout(spacing: 8, lineSpacing: 8) {
                                ForEach(Self.suggestions, id: \.self) { s in
                                    ChipButton(title: s, selected: false) { applySuggestion(s) }
                                }
                            }
                            if model.query.hasFilters {
                                Button("search.clear_filters") { model.query.resetFilters() }
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                    }
                }
                .softTopNavigationEdge()
                .scrollDismissesKeyboard(.immediately)
                .transition(.opacity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(verbatim: String(format: String(localized: "explore.found_cards_format"), locale: .current, Formatters.compact(model.resultCards.count)))
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        if !model.query.hasFilters {
                            authorRow(catalog, trimmed)
                        }
                        CardGridView(
                            cards: model.resultCards,
                            catalog: catalog,
                            namespace: namespace ?? fallbackNamespace,
                            sourcePrefix: "search-",
                            isFavorite: { app.userData.isFavorite($0) },
                            onTap: { card in
                                app.addRecentSearch(trimmed)
                                app.openCard(card.id, siblings: model.resultIDs(), sourceID: "search-\(card.id)")
                            },
                            onMenu: { action, card in app.handleMenu(action, card: card) { albumTarget = $0 } },
                            onPrefetch: { _, index in prefetch(model: model, around: index) }
                        )
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 36)
                }
                .softTopNavigationEdge()
                .scrollDismissesKeyboard(.immediately)
                .scrollIndicators(.hidden)
                .transition(.opacity)
            }
        }
        .animation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion), value: trimmed.isEmpty)
    }

    private func idleContent(_ catalog: Catalog) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !app.recentSearches.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("search.recent")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Button("common.clear") {
                                withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                                    app.clearRecentSearches()
                                }
                            }
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        }
                        FlowLayout(spacing: 8, lineSpacing: 8) {
                            ForEach(app.recentSearches, id: \.self) { term in
                                ChipButton(title: term, selected: false) { applySuggestion(term) }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .transition(.opacity)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("search.try")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(Self.suggestions, id: \.self) { s in
                            ChipButton(title: s, selected: false) { applySuggestion(s) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                Text("search.hint")
                    .font(.footnote)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 16)
            }
            .padding(.top, 8)
            .padding(.bottom, 36)
        }
        .softTopNavigationEdge()
        .scrollDismissesKeyboard(.immediately)
    }

    @ViewBuilder
    private func authorRow(_ catalog: Catalog, _ needle: String) -> some View {
        let folded = SearchIndex.fold(needle)
        let matches = catalog.authors.enumerated().filter { _, author in
            SearchIndex.fold(author.name).contains(folded) || SearchIndex.fold(author.handle).contains(folded)
        }.prefix(6)
        if !matches.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(matches), id: \.offset) { index, author in
                        Button {
                            app.router.push(.author(index: index))
                        } label: {
                            HStack(spacing: 6) {
                                AvatarView(path: author.image, name: author.name, size: 22)
                                Text(author.name)
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Text("@\(author.handle)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textTertiary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.5))
                        }
                        .buttonStyle(ChipPressButtonStyle())
                        .accessibilityLabel(String(format: String(localized: "author.a11y_format"), locale: .current, author.name, author.handle))
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
    }

    // MARK: Actions

    private func applySuggestion(_ term: String) {
        app.searchText = term
        app.search.query.text = term
        app.addRecentSearch(term)
        app.isSearchPresented = false
    }

    private func prefetch(model: ExploreModel, around index: Int) {
        let cards = model.resultCards
        guard index + 1 < cards.count else { return }
        let end = min(index + 9, cards.count)
        let keys = cards[(index + 1)..<end].map { ImageKey(card: $0, variant: .w640) }
        Task { await ImagePipeline.shared.prefetch(keys) }
    }
}
