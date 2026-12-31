import SwiftUI

struct ExploreView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.cardNamespace) private var namespace
    @Namespace private var fallbackNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showFilter = false
    @State private var albumTarget: Card?

    var body: some View {
        CatalogGate { catalog in
            @Bindable var model = app.explore
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    typeFilterBar(catalog, model)
                    if model.query.hasFilters {
                        activeFilterChips(catalog, model)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    resultHeader(model)
                    CardGridView(
                        cards: model.resultCards,
                        catalog: catalog,
                        namespace: namespace ?? fallbackNamespace,
                        sourcePrefix: "explore-",
                        isFavorite: { app.userData.isFavorite($0) },
                        onTap: { card in app.openCard(card.id, siblings: model.resultIDs(), sourceID: "explore-\(card.id)") },
                        onMenu: { action, card in app.handleMenu(action, card: card) { albumTarget = $0 } },
                        onPrefetch: { _, index in prefetch(model: model, around: index) }
                    )
                }
                .padding(.top, 2)
                .padding(.bottom, 36)
                .animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion), value: model.query.hasFilters)
            }
            .softTopNavigationEdge()
            .safeAreaInset(edge: .top, spacing: 0) {
                TabPageHeader(title: "tab.explore") {
                    TabHeaderCapsule {
                        sortMenu(model)
                        FilterToolbarButton(activeCount: model.query.activeFilterCount) {
                            showFilter = true
                        }
                        .frame(minWidth: 40, minHeight: 38)
                        .padding(.trailing, model.query.activeFilterCount > 0 ? 4 : 0)
                        .contentShape(Capsule())
                    }
                }
                .softTopHeaderBackdrop()
            }
            .scrollIndicators(.hidden)
            .background(Theme.bgBase.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showFilter) {
                FilterSheetView(query: $model.query, catalog: catalog)
            }
            .sheet(item: $albumTarget) { card in
                AddToAlbumSheet(card: card)
            }
            .onAppear {
                model.syncFavorites(app.userData.favoriteIDs)
            }
        }
    }

    // MARK: Native type filter bar

    @ViewBuilder
    private func typeFilterBar(_ catalog: Catalog, _ model: ExploreModel) -> some View {
        let isAllSelected = model.query.types.isEmpty
        if #available(iOS 26.0, *) {
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        nativeTypeButton(
                            title: String(localized: "filter.all"),
                            accessibilityTitle: String(localized: "filter.all"),
                            count: catalog.facets.total,
                            selected: isAllSelected
                        ) {
                            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                                model.query.types = []
                            }
                        }
                        ForEach(CardType.ordered, id: \.self) { type in
                            let selected = model.query.types == [type]
                            nativeTypeButton(
                                title: catalog.compactTypeName(type),
                                accessibilityTitle: catalog.typeName(type),
                                count: catalog.facets.byType[type] ?? 0,
                                selected: selected
                            ) {
                                withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                                    model.query.types = selected ? [] : [type]
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                }
            }
            .scrollIndicators(.hidden)
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ChipButton(title: String(localized: "filter.all"), count: catalog.facets.total, selected: isAllSelected) {
                        withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                            model.query.types = []
                        }
                    }
                    ForEach(CardType.ordered, id: \.self) { type in
                        let selected = model.query.types == [type]
                        ChipButton(title: catalog.compactTypeName(type), count: catalog.facets.byType[type] ?? 0, selected: selected) {
                            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                                model.query.types = selected ? [] : [type]
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .background(.bar)
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private func nativeTypeButton(
        title: String,
        accessibilityTitle: String,
        count: Int,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let label = HStack(spacing: 4) {
            Text(title)
            Text(Formatters.compact(count))
                .font(.caption.weight(.regular))
                .opacity(0.75)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .font(AppFont.chip)
        .lineLimit(1)

        if selected {
            Button {
                Haptics.selection()
                action()
            } label: {
                label
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .tint(Theme.accentFill)
            .foregroundStyle(Theme.onAccentFill)
            .controlSize(.small)
            .accessibilityLabel(String(format: String(localized: "discover.category_a11y_format"), locale: .current, accessibilityTitle, count))
            .accessibilityAddTraits(.isSelected)
        } else {
            Button {
                Haptics.selection()
                action()
            } label: {
                label
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .accessibilityLabel(String(format: String(localized: "discover.category_a11y_format"), locale: .current, accessibilityTitle, count))
        }
    }

    // MARK: Active filters

    private func activeFilterChips(_ catalog: Catalog, _ model: ExploreModel) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(model.query.sources).sorted { $0.rawValue < $1.rawValue }, id: \.self) { source in
                    removableChip(source.displayName) { model.query.sources.remove(source) }
                }
                ForEach(Array(model.query.types).sorted { $0.rawValue < $1.rawValue }, id: \.self) { type in
                    removableChip(catalog.typeName(type)) { model.query.types.remove(type) }
                }
                ForEach(Array(model.query.origins).sorted { $0.rawValue < $1.rawValue }, id: \.self) { origin in
                    removableChip(origin.label) { model.query.origins.remove(origin) }
                }
                ForEach(Array(model.query.themeIndices).sorted(), id: \.self) { idx in
                    removableChip(catalog.themeName(idx) ?? String(localized: "filter.section.theme")) { model.query.themeIndices.remove(idx) }
                }
                ForEach(Array(model.query.regionCodes).sorted(), id: \.self) { code in
                    removableChip(catalog.regionName(code) ?? code) { model.query.regionCodes.remove(code) }
                }
                ForEach(Array(model.query.networkIndices).sorted(), id: \.self) { idx in
                    removableChip(catalog.networkName(idx) ?? String(localized: "filter.section.network")) { model.query.networkIndices.remove(idx) }
                }
                ForEach(Array(model.query.issuerSlugs).sorted(), id: \.self) { slug in
                    removableChip(catalog.issuers[slug]?.displayName ?? slug) { model.query.issuerSlugs.remove(slug) }
                }
                if model.query.cleanOnly { removableChip(String(localized: "badge.clean")) { model.query.cleanOnly = false } }
                if model.query.layersOnly { removableChip(String(localized: "badge.layers")) { model.query.layersOnly = false } }
                if model.query.featuredOnly { removableChip(String(localized: "badge.featured")) { model.query.featuredOnly = false } }
                if model.query.favoritesOnly { removableChip(String(localized: "filter.favorites_only")) { model.query.favoritesOnly = false } }
                Button("filter.clear_all") {
                    Haptics.impact(.light, intensity: 0.7)
                    withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                        model.query.resetFilters()
                    }
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.accent)
                .padding(.leading, 4)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    private func removableChip(_ title: String, remove: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                remove()
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.accentSoft, in: Capsule())
        }
        .buttonStyle(ChipPressButtonStyle())
        .accessibilityLabel(String(format: String(localized: "filter.remove_a11y_format"), locale: .current, title))
    }

    // MARK: Result header

    private func resultHeader(_ model: ExploreModel) -> some View {
        HStack {
            Text(verbatim: model.query.trimmedText.isEmpty && !model.query.hasFilters
                 ? String(format: String(localized: "explore.total_cards_format"), locale: .current, Formatters.compact(model.resultCards.count))
                 : String(format: String(localized: "explore.found_cards_format"), locale: .current, Formatters.compact(model.resultCards.count)))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
                .contentTransition(.numericText())
            Spacer()
            Text(model.query.sort.label)
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 16)
    }

    // MARK: Toolbar

    private func sortMenu(_ model: ExploreModel) -> some View {
        Menu {
            Picker("sort.menu_title", selection: Binding(
                get: { model.query.sort },
                set: { newSort in
                    Haptics.selection()
                    withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                        model.query.sort = newSort
                    }
                }
            )) {
                ForEach(CardSort.allCases) { sort in
                    Text(sort.label).tag(sort)
                }
            }
        } label: {
            ToolbarIconLabel(systemImage: "arrow.up.arrow.down")
                .frame(width: 40, height: 38)
                .contentShape(Capsule())
        }
        .accessibilityLabel(String(format: String(localized: "sort.a11y_format"), locale: .current, model.query.sort.label))
    }

    // MARK: Prefetch

    private func prefetch(model: ExploreModel, around index: Int) {
        let cards = model.resultCards
        guard index + 1 < cards.count else { return }
        let end = min(index + 9, cards.count)
        let keys = cards[(index + 1)..<end].map { ImageKey(card: $0, variant: .w640) }
        Task { await ImagePipeline.shared.prefetch(keys) }
    }
}
