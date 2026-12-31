import SwiftUI

struct FilterSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var app
    @Binding var query: CardQuery
    let catalog: Catalog

    @State private var draft: CardQuery
    @State private var cachedResultCount: Int = 0
    @State private var regionSearch = ""
    @State private var issuerSearch = ""
    @State private var showAllRegions = false
    @State private var showAllIssuers = false

    init(query: Binding<CardQuery>, catalog: Catalog) {
        self._query = query
        self.catalog = catalog
        self._draft = State(initialValue: query.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    sourceSection
                    originSection
                    typeSection
                    themeSection
                    regionSection
                    networkSection
                    issuerSection
                    attributesSection
                }
                .padding(16)
                .padding(.bottom, 96)
            }
            .softTopNavigationEdge()
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.bgBase.ignoresSafeArea())
            .navigationTitle("filter.button.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("common.reset") {
                        Haptics.selection()
                        withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                            draft.resetFilters()
                        }
                    }
                    .disabled(!draft.hasFilters)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton(style: .cancel) {
                        dismiss()
                    }
                }
            }
            .overlay(alignment: .bottom) {
                GlassActionBar {
                    Button {
                        Haptics.selection()
                        query = draft
                        dismiss()
                    } label: {
                        Text(verbatim: cachedResultCount > 0
                            ? String(format: String(localized: "filter.show_results_format"), locale: .current, Formatters.compact(cachedResultCount))
                            : String(localized: "filter.no_results"))
                            .font(AppFont.cta)
                            .foregroundStyle(cachedResultCount > 0 ? Theme.onAccentFill : Theme.textTertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                cachedResultCount > 0 ? Theme.accentFill : Theme.surfaceMuted,
                                in: Capsule()
                            )
                            .contentTransition(.numericText())
                    }
                    .buttonStyle(CardPressButtonStyle(pressedScale: 0.98))
                    .padding(6)
                    .disabled(cachedResultCount == 0)
                }
            }
            .onAppear { recomputeCount() }
            .onChange(of: draft) { _, _ in recomputeCount() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func recomputeCount() {
        guard let engine = app.explore.engine else {
            cachedResultCount = catalog.count
            return
        }
        let count = engine.evaluate(draft, favoriteIDs: app.userData.favoriteIDs).count
        withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
            cachedResultCount = count
        }
    }

    // MARK: Sections

    private var sourceSection: some View {
        FilterSection(title: String(localized: "filter.section.source")) {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ChipButton(title: String(localized: "filter.all"), count: catalog.facets.total, selected: draft.sources.isEmpty) {
                    draft.sources = []
                }
                ForEach(CardSource.allCases) { source in
                    ChipButton(
                        title: source.displayName,
                        count: catalog.facets.bySource[source] ?? 0,
                        selected: draft.sources == [source]
                    ) {
                        draft.sources = draft.sources == [source] ? [] : [source]
                    }
                }
            }
        }
    }

    private var originSection: some View {
        FilterSection(title: String(localized: "filter.section.origin")) {
            HStack(spacing: 8) {
                ChipButton(title: String(localized: "filter.all"), selected: draft.origins.isEmpty) { draft.origins = [] }
                ChipButton(title: String(localized: "origin.real"), count: catalog.facets.byOrigin[.real] ?? 0, selected: draft.origins == [.real]) {
                    draft.origins = draft.origins == [.real] ? [] : [.real]
                }
                ChipButton(title: String(localized: "origin.original"), count: catalog.facets.byOrigin[.original] ?? 0, selected: draft.origins == [.original]) {
                    draft.origins = draft.origins == [.original] ? [] : [.original]
                }
            }
        }
    }

    private var typeSection: some View {
        FilterSection(title: String(localized: "filter.section.type")) {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(CardType.ordered, id: \.self) { type in
                    ChipButton(title: catalog.typeName(type), count: catalog.facets.byType[type] ?? 0, selected: draft.types.contains(type)) {
                        toggle(&draft.types, type)
                    }
                }
            }
        }
    }

    private var themeSection: some View {
        let themes = catalog.taxonomy.themes.enumerated()
            .map { (index: $0.offset, info: $0.element, count: catalog.facets.byTheme[$0.offset] ?? 0) }
            .filter { $0.count > 0 }
            .sorted { $0.count > $1.count }
        return FilterSection(title: String(localized: "filter.section.theme")) {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(themes, id: \.index) { theme in
                    ChipButton(title: theme.info.displayName, count: theme.count, selected: draft.themeIndices.contains(theme.index)) {
                        toggle(&draft.themeIndices, theme.index)
                    }
                }
            }
        }
    }

    private var regionSection: some View {
        let all = catalog.facets.byRegion
            .map { (code: $0.key, count: $0.value, name: catalog.regionName($0.key) ?? $0.key) }
            .sorted { $0.count > $1.count }
        let needle = regionSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = needle.isEmpty ? all : all.filter { $0.name.lowercased().contains(needle) || $0.code.lowercased().contains(needle) }
        let visible = (showAllRegions || !needle.isEmpty) ? filtered : Array(filtered.prefix(18))
        return FilterSection(title: String(localized: "filter.section.region")) {
            VStack(alignment: .leading, spacing: 10) {
                FilterSearchField(text: $regionSearch, placeholder: String(localized: "filter.search_region"))
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(visible, id: \.code) { item in
                        ChipButton(title: item.name, count: item.count, selected: draft.regionCodes.contains(item.code)) {
                            toggle(&draft.regionCodes, item.code)
                        }
                    }
                }
                if needle.isEmpty && all.count > 18 {
                    Button(showAllRegions
                        ? String(localized: "common.collapse")
                        : String(format: String(localized: "filter.expand_regions_format"), locale: .current, all.count)) {
                        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                            showAllRegions.toggle()
                        }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private var networkSection: some View {
        let networks = catalog.facets.byNetwork
            .map { (index: $0.key, count: $0.value, name: catalog.networkName($0.key) ?? "") }
            .filter { $0.count > 0 }
            .sorted { $0.count > $1.count }
        return FilterSection(title: String(localized: "filter.section.network")) {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(networks, id: \.index) { item in
                    ChipButton(title: item.name, count: item.count, selected: draft.networkIndices.contains(item.index)) {
                        toggle(&draft.networkIndices, item.index)
                    }
                }
            }
        }
    }

    private var issuerSection: some View {
        let all = catalog.facets.byIssuer
            .map { (slug: $0.key, count: $0.value, name: catalog.issuers[$0.key]?.displayName ?? $0.key) }
            .sorted { $0.count > $1.count }
        let needle = issuerSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = needle.isEmpty ? all : all.filter { $0.name.lowercased().contains(needle) || $0.slug.lowercased().contains(needle) }
        let visible = (showAllIssuers || !needle.isEmpty) ? filtered : Array(filtered.prefix(12))
        return FilterSection(title: String(localized: "filter.section.issuer")) {
            VStack(alignment: .leading, spacing: 10) {
                FilterSearchField(text: $issuerSearch, placeholder: String(localized: "filter.search_issuer"))
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(visible, id: \.slug) { item in
                        ChipButton(title: item.name, count: item.count, selected: draft.issuerSlugs.contains(item.slug)) {
                            toggle(&draft.issuerSlugs, item.slug)
                        }
                    }
                }
                if needle.isEmpty && all.count > 12 {
                    Button(showAllIssuers
                        ? String(localized: "common.collapse")
                        : String(format: String(localized: "filter.expand_issuers_format"), locale: .current, all.count)) {
                        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                            showAllIssuers.toggle()
                        }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private var attributesSection: some View {
        FilterSection(title: String(localized: "filter.section.attributes")) {
            VStack(spacing: 0) {
                attributeToggle(String(localized: "filter.attr.clean_only"), count: catalog.facets.clean, isOn: $draft.cleanOnly)
                Divider()
                attributeToggle(String(localized: "filter.attr.layers_only"), count: catalog.facets.layers, isOn: $draft.layersOnly)
                Divider()
                attributeToggle(String(localized: "filter.attr.featured_only"), count: catalog.facets.featured, isOn: $draft.featuredOnly)
                Divider()
                attributeToggle(String(localized: "filter.attr.favorites_only"), count: app.userData.favorites.count, isOn: $draft.favoritesOnly)
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
        }
    }

    private func attributeToggle(_ title: String, count: Int, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 6) {
                Text(title).font(.subheadline).foregroundStyle(Theme.textPrimary)
                Text(Formatters.compact(count)).font(.footnote).foregroundStyle(Theme.textTertiary).monospacedDigit()
            }
        }
        .tint(Theme.accentFill)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func toggle<T: Hashable>(_ set: inout Set<T>, _ value: T) {
        if set.contains(value) { set.remove(value) } else { set.insert(value) }
    }
}

struct FilterSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

struct FilterSearchField: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
            TextField(placeholder, text: $text)
                .font(.subheadline)
                .foregroundStyle(Theme.textPrimary)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
    }
}
