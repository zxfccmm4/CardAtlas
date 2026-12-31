import SwiftUI

struct DiscoverView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.cardNamespace) private var namespace
    @Namespace private var fallbackNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var albumTarget: Card?
    @State private var containerWidth: CGFloat = 393

    var body: some View {
        @Bindable var router = app.router
        return CatalogGate { catalog in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        featuredSection(catalog).id("featured")
                        sourcesSection(catalog).id("sources")
                        categorySection(catalog).id("categories")
                        cardentifySection(catalog).id("cardentify")
                        themeSection(catalog).id("themes")
                        recentSection(catalog).id("recent")
                        latestSection(catalog).id("latest")
                        footer(catalog)
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 36)
                }
                .softTopNavigationEdge()
                .safeAreaInset(edge: .top, spacing: 0) {
                    TabPageHeader(title: "tab.discover") {
                        TabHeaderCapsule {
                            Button {
                                Haptics.impact(.light, intensity: 0.6)
                                app.router.push(.favorites)
                            } label: {
                                ToolbarIconLabel(systemImage: "heart")
                                    .frame(width: 40, height: 38)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(IconPressButtonStyle())
                            .accessibilityLabel("tab.favorites")
                            .accessibilityIdentifier("discoverFavoritesButton")

                            Button {
                                Haptics.impact(.soft, intensity: 0.6)
                                router.presentWander = true
                            } label: {
                                ToolbarIconLabel(systemImage: "shuffle")
                                    .frame(width: 40, height: 38)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(IconPressButtonStyle())
                            .accessibilityLabel("discover.wander")

                            Button {
                                Haptics.selection()
                                app.router.push(.settings)
                            } label: {
                                ToolbarIconLabel(systemImage: "gearshape")
                                    .frame(width: 40, height: 38)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(IconPressButtonStyle())
                            .accessibilityLabel("settings.nav_title")
                        }
                    }
                    .softTopHeaderBackdrop()
                }
                .scrollIndicators(.hidden)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                    if abs(newWidth - containerWidth) > 2 { containerWidth = newWidth }
                }
                .task(id: app.router.discoverScrollTarget) {
                    guard let target = app.router.discoverScrollTarget else { return }
                    app.router.discoverScrollTarget = nil
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                }
            }
            .background(Theme.bgBase.ignoresSafeArea())
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(isPresented: $router.presentWander) {
            WanderView()
        }
        .sheet(item: $albumTarget) { card in
            AddToAlbumSheet(card: card)
        }
    }

    // MARK: Featured

    private func featuredSection(_ catalog: Catalog) -> some View {
        let featured = catalog.featuredCards
        let ids = featured.map(\.id)
        let cardW = min(max(containerWidth * 0.77, 268), 340)
        let reduce = reduceMotion
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(
                    title: String(localized: "discover.section.featured"),
                    trailing: String(format: String(localized: "common.card_count_format"), locale: .current, Formatters.compact(featured.count))
                )
                Spacer()
                Button {
                    app.openExplore { $0.featuredOnly = true }
                } label: {
                    HStack(spacing: 3) {
                        Text("discover.see_all")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.accent)
                }
                .padding(.trailing, Theme.editorialMargin)
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(featured) { card in
                        let srcID = "featured-\(card.id)"
                        let tint = AmbientTint.pastelColor(for: card.dominantColorHex, isDark: colorScheme == .dark)
                        Button {
                            Haptics.impact(.light, intensity: 0.5)
                            app.openCard(card.id, siblings: ids, sourceID: srcID)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                RemoteCardImage(card: card, variant: .w1024, cornerRadius: 14)
                                    .overlay {
                                        CardSpecularRim(cornerRadius: 14, isDark: colorScheme == .dark, lineWidth: 0.65)
                                    }
                                    .shadow(
                                        color: .black.opacity(colorScheme == .dark ? 0.36 : 0.09),
                                        radius: 8,
                                        x: 0,
                                        y: 4
                                    )
                                    .shadow(
                                        color: tint.opacity(colorScheme == .dark ? 0.30 : 0.20),
                                        radius: 18,
                                        x: 0,
                                        y: 10
                                    )
                                Text(catalog.displayTitle(for: card))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Text(featuredMeta(card, catalog))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textTertiary)
                                    .lineLimit(1)
                            }
                            .frame(width: cardW, alignment: .leading)
                        }
                        .buttonStyle(CardPressButtonStyle(pressedScale: 0.975))
                        .zoomTransitionSource(id: srcID, in: namespace ?? fallbackNamespace)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content
                                .scaleEffect(reduce || phase.isIdentity ? 1 : 0.955)
                                .opacity(reduce || phase.isIdentity ? 1 : 0.80)
                        }
                        .accessibilityLabel("\(catalog.displayTitle(for: card)), \(featuredMeta(card, catalog))")
                        .accessibilityIdentifier("featuredCard")
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, Theme.editorialMargin)
                .padding(.vertical, 6)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }

    private func featuredMeta(_ card: Card, _ catalog: Catalog) -> String {
        var parts: [String] = []
        if let origin = card.origin { parts.append(origin.label) }
        if let issuer = catalog.issuerDisplayName(for: card) { parts.append(issuer) }
        parts.append(catalog.typeName(card.type))
        return parts.joined(separator: " · ")
    }

    // MARK: Data Sources

    private func sourcesSection(_ catalog: Catalog) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 10, alignment: .top),
            GridItem(.flexible(), spacing: 10, alignment: .top),
        ]
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: String(localized: "discover.section.sources"), trailing: nil)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(CardSource.allCases) { source in
                    let count = catalog.facets.bySource[source] ?? 0
                    if count > 0 {
                        Button {
                            Haptics.selection()
                            app.openExplore { $0.sources = [source] }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: source.symbolName)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(source == .cardentify ? .teal : Theme.accent)
                                    .frame(width: 32, height: 32)
                                    .background(
                                        (source == .cardentify ? Color.teal.opacity(0.14) : Theme.accentSoft),
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: source.displayName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text(verbatim: String(format: String(localized: "common.card_count_format"), locale: .current, Formatters.compact(count)))
                                        .font(.caption)
                                        .foregroundStyle(Theme.textTertiary)
                                        .monospacedDigit()
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
                            .shadow(color: .black.opacity(0.025), radius: 6, x: 0, y: 2)
                        }
                        .buttonStyle(CardPressButtonStyle(pressedScale: 0.96))
                        .accessibilityIdentifier("sourceTile-\(source.rawValue)")
                    }
                }
            }
            .padding(.horizontal, Theme.editorialMargin)
        }
    }

    // MARK: Cardentify shelf

    @ViewBuilder
    private func cardentifySection(_ catalog: Catalog) -> some View {
        let items = Array(catalog.cardentifyCards.prefix(12))
        if !items.isEmpty {
            let ids = catalog.cardentifyCards.map(\.id)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeader(
                        title: String(localized: "discover.section.cardentify"),
                        trailing: String(format: String(localized: "common.card_count_format"), locale: .current, Formatters.compact(catalog.cardentifyCards.count))
                    )
                    Spacer()
                    Button {
                        app.openExplore { $0.sources = [.cardentify] }
                    } label: {
                        HStack(spacing: 3) {
                            Text("discover.see_all")
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.accent)
                    }
                    .padding(.trailing, Theme.editorialMargin)
                }
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(items) { card in
                            let srcID = "cardentify-\(card.id)"
                            Button {
                                Haptics.impact(.light, intensity: 0.5)
                                app.openCard(card.id, siblings: ids, sourceID: srcID)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    RemoteCardImage(card: card, variant: .w640, cornerRadius: Theme.Radius.cardSmall)
                                        .overlay {
                                            CardSpecularRim(cornerRadius: Theme.Radius.cardSmall, isDark: colorScheme == .dark, lineWidth: 0.5)
                                        }
                                        .frame(width: 176)
                                        .shadow(color: Theme.gridShadow, radius: 6, x: 0, y: 3)
                                    Text(catalog.displayTitle(for: card))
                                        .font(AppFont.cardTitleCompact)
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                        .frame(width: 176, alignment: .leading)
                                    Text(cardentifyMeta(card, catalog))
                                        .font(AppFont.meta)
                                        .foregroundStyle(Theme.textTertiary)
                                        .lineLimit(1)
                                        .frame(width: 176, alignment: .leading)
                                }
                            }
                            .buttonStyle(CardPressButtonStyle())
                            .zoomTransitionSource(id: srcID, in: namespace ?? fallbackNamespace)
                            .accessibilityLabel("\(catalog.displayTitle(for: card)), \(cardentifyMeta(card, catalog))")
                        }
                    }
                    .padding(.horizontal, Theme.editorialMargin)
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func cardentifyMeta(_ card: Card, _ catalog: Catalog) -> String {
        var parts: [String] = []
        if let issuer = catalog.issuerDisplayName(for: card) { parts.append(issuer) }
        if let sub = card.localizedSubtype { parts.append(sub) }
        if let bin = card.bins.first { parts.append("BIN \(bin)") }
        return parts.isEmpty ? "Cardentify" : parts.joined(separator: " · ")
    }

    // MARK: Categories (strict equal-height grid with tinted icon badges)

    private func categorySection(_ catalog: Catalog) -> some View {
        let cols = containerWidth >= 700 ? 6 : 3
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: cols)
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: String(localized: "discover.section.categories"), trailing: nil)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(CardType.ordered, id: \.self) { type in
                    let count = catalog.facets.byType[type] ?? 0
                    Button {
                        Haptics.selection()
                        app.openExplore { $0.types = [type] }
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: type.symbolName)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 30, height: 30)
                                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(catalog.compactTypeName(type))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                Text(verbatim: String(format: String(localized: "common.card_count_format"), locale: .current, Formatters.compact(count)))
                                    .font(.caption)
                                    .foregroundStyle(Theme.textTertiary)
                                    .monospacedDigit()
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.025), radius: 6, x: 0, y: 2)
                    }
                    .buttonStyle(CardPressButtonStyle(pressedScale: 0.96))
                    .accessibilityLabel(String(format: String(localized: "discover.category_a11y_format"), locale: .current, catalog.typeName(type), count))
                }
            }
            .padding(.horizontal, Theme.editorialMargin)
        }
    }

    // MARK: Themes

    private func themeSection(_ catalog: Catalog) -> some View {
        let themes = catalog.taxonomy.themes.enumerated()
            .map { (index: $0.offset, info: $0.element, count: catalog.facets.byTheme[$0.offset] ?? 0) }
            .filter { $0.count > 0 }
            .sorted { $0.count > $1.count }
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: String(localized: "discover.section.themes"), trailing: nil)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(themes, id: \.index) { theme in
                        ChipButton(title: theme.info.displayName, count: theme.count, selected: false) {
                            app.openExplore { $0.themeIndices = [theme.index] }
                        }
                    }
                }
                .padding(.horizontal, Theme.editorialMargin)
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    // MARK: Recently viewed

    @ViewBuilder
    private func recentSection(_ catalog: Catalog) -> some View {
        let cards = app.userData.history.compactMap { catalog.card($0.cardID) }.prefix(10)
        if !cards.isEmpty {
            let list = Array(cards)
            let ids = list.map(\.id)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeader(title: String(localized: "discover.section.recent"), trailing: nil)
                    Spacer()
                    Button("common.clear") {
                        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                            app.userData.clearHistory()
                        }
                        Haptics.impact(.light, intensity: 0.7)
                        app.showToast(String(localized: "toast.history_cleared"), symbol: "trash")
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.trailing, Theme.editorialMargin)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(list) { card in
                            let srcID = "recent-\(card.id)"
                            Button {
                                Haptics.impact(.light, intensity: 0.5)
                                app.openCard(card.id, siblings: ids, sourceID: srcID)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    RemoteCardImage(card: card, variant: .w480, cornerRadius: Theme.Radius.cardSmall)
                                        .overlay {
                                            CardSpecularRim(cornerRadius: Theme.Radius.cardSmall, isDark: colorScheme == .dark, lineWidth: 0.5)
                                        }
                                        .frame(width: 128)
                                    Text(catalog.displayTitle(for: card))
                                        .font(AppFont.cardTitleCompact)
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                        .frame(width: 128, alignment: .leading)
                                }
                            }
                            .buttonStyle(CardPressButtonStyle())
                            .zoomTransitionSource(id: srcID, in: namespace ?? fallbackNamespace)
                            .accessibilityLabel(catalog.displayTitle(for: card))
                        }
                    }
                    .padding(.horizontal, Theme.editorialMargin)
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    // MARK: Latest

    private func latestSection(_ catalog: Catalog) -> some View {
        let latest = Array(catalog.latestCards.prefix(8))
        let ids = catalog.latestCards.map(\.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: String(localized: "discover.section.latest"), trailing: nil)
                Spacer()
                Button {
                    app.openExplore { $0.sort = .latest }
                } label: {
                    HStack(spacing: 3) {
                        Text(verbatim: String(format: String(localized: "discover.all_cards_format"), locale: .current, catalog.count.formatted(.number.locale(.current))))
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.accent)
                }
                .padding(.trailing, Theme.editorialMargin)
            }
            CardGridView(
                cards: latest,
                catalog: catalog,
                namespace: namespace ?? fallbackNamespace,
                sourcePrefix: "latest-",
                isFavorite: { app.userData.isFavorite($0) },
                onTap: { card in app.openCard(card.id, siblings: ids, sourceID: "latest-\(card.id)") },
                onMenu: { action, card in app.handleMenu(action, card: card) { albumTarget = $0 } },
                onPrefetch: { card, _ in prefetch(card) },
                horizontalMargin: Theme.editorialMargin
            )
        }
    }

    private func footer(_ catalog: Catalog) -> some View {
        Text(verbatim: String(format: String(localized: "discover.footer_format"), locale: .current, catalog.dataDate))
            .font(.caption2)
            .foregroundStyle(Theme.textTertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.editorialMargin)
            .padding(.top, 8)
    }

    private func prefetch(_ card: Card) {
        let key = ImageKey(card: card, variant: .w640)
        Task { await ImagePipeline.shared.prefetch([key]) }
    }
}

struct SectionHeader: View {
    let title: String
    let trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(AppFont.sectionTitle)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let trailing {
                Text(trailing)
                    .font(.footnote)
                    .foregroundStyle(Theme.textTertiary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, Theme.editorialMargin)
    }
}
