import SwiftUI

/// User-configurable scroll orientation for the Home card showcase.
enum HomeScrollAxis: String, CaseIterable, Identifiable, Sendable {
    static let storageKey = "homeScrollAxis"

    case vertical
    case horizontal

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .vertical: String(localized: "home.axis.vertical")
        case .horizontal: String(localized: "home.axis.horizontal")
        }
    }

    var shortLabel: String {
        switch self {
        case .vertical: String(localized: "settings.browsing.home_axis.vertical")
        case .horizontal: String(localized: "settings.browsing.home_axis.horizontal")
        }
    }

    var symbol: String {
        switch self {
        case .vertical: "arrow.up.and.down"
        case .horizontal: "arrow.left.and.right"
        }
    }
}

/// Gallery-style Home showcase for CardAtlas:
/// - Single-line header echoing the bottom Liquid Glass geometry (`[axis pill] (menu orb)`)
/// - Borderless typographic deck tabs with an animated accent underline
/// - Luminous full-bleed stage washed in each card's dominant color
/// - Level centered gallery carousel (horizontal) OR refined Wallet Rolodex (vertical)
/// - Borderless editorial placard aligned flush with the hero card
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.cardNamespace) private var namespace
    @Namespace private var fallbackNamespace
    @Namespace private var axisPillNamespace
    @Namespace private var deckTabNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme

    enum Deck: String, CaseIterable, Identifiable {
        case featured
        case popular
        case latest
        case cardentify
        case favorites

        var id: String { rawValue }

        var chipTitle: String {
            switch self {
            case .featured: String(localized: "home.chip.featured")
            case .popular: String(localized: "home.chip.popular")
            case .latest: String(localized: "home.chip.latest")
            case .cardentify: String(localized: "home.chip.cardentify")
            case .favorites: String(localized: "home.chip.favorites")
            }
        }

        var menuTitle: String {
            switch self {
            case .featured: String(localized: "home.deck.featured")
            case .popular: String(localized: "home.deck.popular")
            case .latest: String(localized: "home.deck.latest")
            case .cardentify: String(localized: "home.deck.cardentify")
            case .favorites: String(localized: "home.deck.favorites")
            }
        }

        var symbol: String {
            switch self {
            case .featured: "sparkles"
            case .popular: "flame"
            case .latest: "clock"
            case .cardentify: "creditcard.and.123"
            case .favorites: "heart"
            }
        }
    }

    @State private var deck: Deck = .featured
    @State private var cachedPopular: [Card] = []
    @State private var verticalPosition: Double = 0
    @State private var horizontalPosition: Double = 0
    @State private var dragStartPosition: Double?
    @State private var lockedGestureAxis: DragGestureAxis = .none
    @State private var crossAxisSwipeX: CGFloat = 0
    @State private var lastDetentIndex: Int = 0
    @State private var isDraggingStage: Bool = false
    @State private var didTriggerEdgeHaptic: Bool = false
    @State private var didCrossHorizontalThreshold: Bool = false
    @State private var landedSequence: Int = 0
    @State private var landedDirection: Int = 1
    @State private var landedCardID: String?
    @State private var albumTarget: Card?
    @State private var showQuickJump = false
    @State private var stageSize: CGSize = CGSize(width: 402, height: 480)

    private enum DragGestureAxis { case none, vertical, horizontal }

    private var scrollAxis: HomeScrollAxis { app.homeScrollAxis }

    var body: some View {
        @Bindable var router = app.router
        return CatalogGate { catalog in
            let cards = cards(for: deck, catalog: catalog)
            let safeCount = cards.count
            let activePosition = scrollAxis == .horizontal ? horizontalPosition : verticalPosition
            let activeIdx = normalizedIndex(Int(round(activePosition)), count: safeCount)
            let activeCard = safeCount > 0 ? cards[activeIdx] : nil

            ZStack {
                ambientBackdrop(for: activeCard, position: activePosition)

                VStack(spacing: 0) {
                    topHeader(catalog: catalog, activeCard: activeCard, deckCards: cards)

                    deckTabStrip(catalog: catalog)
                        .padding(.top, 6)

                    if cards.isEmpty {
                        emptyFavoritesView
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ZStack {
                            if scrollAxis == .horizontal {
                                horizontalCarouselStage(
                                    catalog: catalog,
                                    cards: cards,
                                    activeIndex: activeIdx
                                )
                                .transition(.asymmetric(
                                    insertion: .scale(scale: 0.96).combined(with: .opacity),
                                    removal: .opacity
                                ))
                            } else {
                                verticalRolodexStage(
                                    catalog: catalog,
                                    cards: cards,
                                    activeIndex: activeIdx
                                )
                                .transition(.asymmetric(
                                    insertion: .scale(scale: 0.96).combined(with: .opacity),
                                    removal: .opacity
                                ))
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onGeometryChange(for: CGSize.self) { proxy in
                            proxy.size
                        } action: { newSize in
                            guard newSize.width.isFinite, newSize.height.isFinite,
                                  newSize.width > 100, newSize.height > 100 else { return }
                            if abs(newSize.width - stageSize.width) > 2 || abs(newSize.height - stageSize.height) > 2 {
                                stageSize = newSize
                            }
                        }

                        if let activeCard {
                            editorialPlacard(
                                catalog: catalog,
                                card: activeCard,
                                index: activeIdx,
                                total: safeCount,
                                siblings: cards.map(\.id)
                            )
                            .frame(width: placardWidth(for: stageSize))
                            .padding(.top, scrollAxis == .horizontal ? 6 : 10)
                            .padding(.bottom, bottomPlacardPadding)
                        }
                    }
                }
            }
            .background(Theme.bgBase.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                handleHomeAppear(catalog: catalog)
            }
            .onChange(of: app.router.homeDeckRequest) { _, _ in
                applyPendingHomeRequest(catalog: catalog)
            }
            .onChange(of: app.router.homeCardIndexRequest) { _, _ in
                applyPendingHomeRequest(catalog: catalog)
            }
            .onChange(of: app.router.homeQuickJumpRequest) { _, _ in
                applyPendingHomeRequest(catalog: catalog)
            }
            .onChange(of: activeIdx) { old, new in
                guard !cards.isEmpty, old != new else { return }
                prefetchAround(index: new, in: cards)
            }
            .onChange(of: cards.count) { _, newCount in
                if newCount == 0 {
                    verticalPosition = 0
                    horizontalPosition = 0
                    lastDetentIndex = 0
                } else if deck == .favorites {
                    let maxPos = Double(newCount - 1)
                    verticalPosition = min(max(verticalPosition, 0), maxPos)
                    horizontalPosition = min(max(horizontalPosition, 0), maxPos)
                    lastDetentIndex = Int(round(scrollAxis == .horizontal ? horizontalPosition : verticalPosition))
                }
            }
            .task(id: catalog.generatedAt) {
                cachedPopular = Array(catalog.cards.sorted { $0.downloadCount > $1.downloadCount }.prefix(24))
            }
        }
        .fullScreenCover(isPresented: $router.presentWander) {
            WanderView()
        }
        .sheet(item: $albumTarget) { card in
            AddToAlbumSheet(card: card)
        }
        .sheet(isPresented: $showQuickJump) {
            quickJumpSheetContent()
        }
    }

    private func handleHomeAppear(catalog: Catalog) {
        if cachedPopular.isEmpty {
            cachedPopular = Array(catalog.cards.sorted { $0.downloadCount > $1.downloadCount }.prefix(24))
        }
        applyPendingHomeRequest(catalog: catalog)
        let currentCards = cards(for: deck, catalog: catalog)
        guard !currentCards.isEmpty else { return }
        let rawPos = scrollAxis == .horizontal ? horizontalPosition : verticalPosition
        let idx = normalizedIndex(Int(round(rawPos)), count: currentCards.count)
        prefetchAround(index: idx, in: currentCards)
    }

    @ViewBuilder
    private func quickJumpSheetContent() -> some View {
        if let catalog = app.catalogStore.catalog {
            let list = cards(for: deck, catalog: catalog)
            let rawPos = scrollAxis == .horizontal ? horizontalPosition : verticalPosition
            let activeIdx = normalizedIndex(Int(round(rawPos)), count: list.count)
            HomeQuickJumpSheet(
                deckTitle: deck.menuTitle,
                cards: list,
                catalog: catalog,
                activeIndex: activeIdx,
                onSelect: { targetIndex in
                    showQuickJump = false
                    jumpToCard(at: targetIndex, count: list.count)
                },
                onRandomCard: {
                    guard list.count > 1 else { return }
                    var candidates = Array(0..<list.count)
                    candidates.removeAll { $0 == activeIdx }
                    if let pick = candidates.randomElement() {
                        showQuickJump = false
                        jumpToCard(at: pick, count: list.count)
                    }
                },
                onWander: {
                    showQuickJump = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 280_000_000)
                        app.router.presentWander = true
                    }
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: Luminous Atmospheric Backdrop

    private func homeAmbientColor(for hex: String?) -> Color {
        AmbientTint.pastelColor(for: hex, isDark: colorScheme == .dark)
    }

    private func ambientBackdrop(for card: Card?, position: Double) -> some View {
        let isDark = colorScheme == .dark
        let tint = homeAmbientColor(for: card?.dominantColorHex)
        let frac = reduceMotion ? 0 : (position - round(position)).clamped(to: -0.5...0.5)
        let centerX = scrollAxis == .horizontal ? (0.50 - frac * 0.14) : 0.50
        let centerY = scrollAxis == .vertical ? (0.44 - frac * 0.10) : 0.44

        return ZStack {
            Theme.bgBase

            if card != nil {
                // Primary gallery skylight bloom positioned behind the hero card with subtle drag parallax.
                RadialGradient(
                    colors: [
                        tint.opacity(isDark ? 0.38 : 0.30),
                        tint.opacity(isDark ? 0.15 : 0.11),
                        .clear,
                    ],
                    center: UnitPoint(x: centerX, y: centerY),
                    startRadius: 24,
                    endRadius: isDark ? 440 : 410
                )

                // Soft off-axis wash so the atmosphere feels layered rather than circular.
                RadialGradient(
                    colors: [
                        tint.opacity(isDark ? 0.18 : 0.14),
                        .clear,
                    ],
                    center: UnitPoint(x: 0.82 + frac * 0.06, y: 0.18),
                    startRadius: 12,
                    endRadius: 270
                )
            }

            // Gentle edge veil keeps top chrome & Liquid Glass tab bar crisp and harmonious.
            LinearGradient(
                stops: [
                    .init(color: Theme.bgBase.opacity(isDark ? 0.32 : 0.38), location: 0.0),
                    .init(color: .clear, location: 0.20),
                    .init(color: .clear, location: 0.74),
                    .init(color: Theme.bgBase.opacity(isDark ? 0.38 : 0.48), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .animation(AppMotion.resolve(AppMotion.ambient, reduceMotion: reduceMotion), value: card?.id)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: Header (Mirrors bottom Liquid Glass geometry)

    private func topHeader(catalog: Catalog, activeCard: Card?, deckCards: [Card]) -> some View {
        TabPageHeader(title: "tab.home") {
            HStack(spacing: 8) {
                axisTogglePill
                TabHeaderOrbButton {
                    Haptics.impact(.light, intensity: 0.6)
                    app.router.push(.favorites)
                } content: {
                    ToolbarIconLabel(systemImage: "heart")
                }
                .accessibilityLabel("tab.favorites")
                .accessibilityIdentifier("homeFavoritesButton")
                overflowMenu(catalog: catalog, activeCard: activeCard, deckCards: deckCards)
            }
        }
    }

    private var axisTogglePill: some View {
        let isDark = colorScheme == .dark
        let thumbFill = isDark ? Color.white.opacity(0.20) : Theme.surface
        let thumbShadow = isDark ? Color.clear : Color.black.opacity(0.08)

        return HStack(spacing: 2) {
            ForEach(HomeScrollAxis.allCases) { option in
                let isSelected = scrollAxis == option
                Button {
                    setScrollAxis(option)
                } label: {
                    Image(systemName: option.symbol)
                        .font(.footnote.weight(isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textTertiary.opacity(isDark ? 0.82 : 0.58))
                        .frame(width: 38, height: 38)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(thumbFill)
                                    .shadow(color: thumbShadow, radius: 5, x: 0, y: 1.5)
                                    .matchedGeometryEffect(id: "axisPillThumb", in: axisPillNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.menuTitle)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(option == .vertical ? "homeAxisVertical" : "homeAxisHorizontal")
            }
        }
        .padding(3)
        .appGlassSurface(in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("homeAxisToggle")
    }

    private func overflowMenu(catalog: Catalog, activeCard: Card?, deckCards: [Card]) -> some View {
        Menu {
            Section {
                ForEach(Deck.allCases) { item in
                    Button {
                        switchDeck(to: item, catalog: catalog)
                    } label: {
                        let label: String = {
                            if item == .favorites {
                                return String(
                                    format: String(localized: "home.deck.favorites_count_format"),
                                    locale: .current,
                                    app.userData.favorites.count
                                )
                            }
                            return item.menuTitle
                        }()
                        if item == deck {
                            Label(label, systemImage: "checkmark")
                        } else {
                            Label(label, systemImage: item.symbol)
                        }
                    }
                }
            }
            Section("home.axis.menu_title") {
                ForEach(HomeScrollAxis.allCases) { option in
                    Button {
                        setScrollAxis(option)
                    } label: {
                        if option == scrollAxis {
                            Label(option.menuTitle, systemImage: "checkmark")
                        } else {
                            Label(option.menuTitle, systemImage: option.symbol)
                        }
                    }
                }
            }
            Divider()
            if let activeCard {
                Button {
                    Haptics.impact(.light, intensity: 0.6)
                    app.openCard(activeCard.id, siblings: deckCards.map(\.id), sourceID: "home-\(activeCard.id)")
                } label: {
                    Label("home.menu.view_detail", systemImage: "info.circle")
                }
            }
            Button {
                Haptics.impact(.soft, intensity: 0.6)
                app.router.presentWander = true
            } label: {
                Label("discover.wander", systemImage: "shuffle")
            }
            Button {
                Haptics.selection()
                app.router.push(.settings)
            } label: {
                Label("settings.nav_title", systemImage: "gearshape")
            }
        } label: {
            ToolbarIconLabel(systemImage: "ellipsis")
                .frame(width: 44, height: 44)
                .appGlassInteractiveSurface(in: Circle())
        }
        .buttonStyle(IconPressButtonStyle())
        .accessibilityLabel("home.menu.a11y")
        .accessibilityIdentifier("homeMenuButton")
    }

    // MARK: Borderless Typographic Deck Tabs

    private func deckTabStrip(catalog: Catalog) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 22) {
                ForEach(Deck.allCases) { item in
                    let isSelected = deck == item
                    let favCount = app.userData.favorites.count
                    Button {
                        switchDeck(to: item, catalog: catalog)
                    } label: {
                        HStack(spacing: 4) {
                            Text(item.chipTitle)
                                .font(.subheadline.weight(isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                            if item == .favorites && favCount > 0 {
                                Text("\(favCount)")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(isSelected ? Theme.accent : Theme.textTertiary)
                            }
                        }
                        .padding(.top, 4)
                        .padding(.bottom, 7)
                        .overlay(alignment: .bottom) {
                            if isSelected {
                                Capsule()
                                    .fill(Theme.accent)
                                    .frame(height: 2.5)
                                    .matchedGeometryEffect(id: "deckUnderline", in: deckTabNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Stage Geometry

    private var bottomPlacardPadding: CGFloat {
        if scrollAxis == .horizontal {
            return 34
        }
        if #available(iOS 26.0, *) {
            return 24
        }
        return 20
    }

    private func horizontalCardWidth(for size: CGSize) -> CGFloat {
        if size.width >= 600 {
            let widthCap = min(size.width * 0.64, 500)
            let heightCap = max(200, (size.height - 64) * 0.86) * CardAspect.ratio
            return max(260, min(widthCap, heightCap))
        }
        // Locks hero card left/right edges precisely onto the 24 pt page margin grid
        // while leaving a clean 14 pt peek of adjacent cards on both screen edges.
        let widthCap = min(size.width - 48, 360)
        let heightCap = max(180, (size.height - 68) * 0.88) * CardAspect.ratio
        return max(220, min(widthCap, heightCap))
    }

    private func verticalCardWidth(for size: CGSize) -> CGFloat {
        let widthCap: CGFloat = size.width >= 600 ? min(size.width * 0.60, 460) : min(size.width - 52, 350)
        let heightCap: CGFloat = (size.height / 2.18) * CardAspect.ratio
        return max(220, min(widthCap, heightCap))
    }

    private func activeCardWidth(for size: CGSize) -> CGFloat {
        scrollAxis == .horizontal ? horizontalCardWidth(for: size) : verticalCardWidth(for: size)
    }

    private func placardWidth(for size: CGSize) -> CGFloat {
        if size.width >= 600 {
            return min(max(activeCardWidth(for: size), 320), size.width - 64)
        }
        return max(240, size.width - 48)
    }

    // MARK: Horizontal Museum Carousel Stage

    private func horizontalCarouselStage(catalog: Catalog, cards: [Card], activeIndex: Int) -> some View {
        let cardW = horizontalCardWidth(for: stageSize)
        let ns = namespace ?? fallbackNamespace
        let siblings = cards.map(\.id)
        let loops = cards.count >= 5

        return VStack(spacing: 0) {
            Spacer(minLength: 16)

            GalleryCarouselContent(
                cards: cards,
                catalog: catalog,
                position: horizontalPosition,
                activeIndex: activeIndex,
                cardWidth: cardW,
                stageWidth: stageSize.width,
                displayScale: displayScale,
                reduceMotion: reduceMotion,
                isDark: colorScheme == .dark,
                isDragging: isDraggingStage,
                loops: loops,
                landedSequence: landedSequence,
                landedDirection: landedDirection,
                landedCardID: landedCardID,
                namespace: ns,
                ambientColorForHex: { homeAmbientColor(for: $0) },
                isFavorite: { app.userData.isFavorite($0) },
                onTapHero: { card in
                    Haptics.impact(.light, intensity: 0.6)
                    app.openCard(card.id, siblings: siblings, sourceID: "home-\(card.id)")
                },
                onTapNeighbor: { targetIndex, delta in
                    snapHorizontal(
                        to: targetIndex,
                        current: horizontalPosition,
                        count: cards.count,
                        loops: loops,
                        directionHint: delta >= 0 ? 1 : -1
                    )
                },
                onMenu: { action, card in
                    app.handleMenu(action, card: card) { albumTarget = $0 }
                }
            )
            .frame(maxWidth: .infinity)
            .frame(height: cardW / CardAspect.ratio + 50)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .local)
                    .onChanged { value in
                        handleHorizontalDragChanged(value, count: cards.count, cardWidth: cardW, loops: loops)
                    }
                    .onEnded { value in
                        handleHorizontalDragEnded(value, count: cards.count, cardWidth: cardW, loops: loops)
                    }
            )

            Spacer(minLength: 16)
        }
    }

    // MARK: Vertical Wallet Rolodex Stage

    private func verticalRolodexStage(catalog: Catalog, cards: [Card], activeIndex: Int) -> some View {
        let vWidth = verticalCardWidth(for: stageSize)
        let ns = namespace ?? fallbackNamespace
        let siblings = cards.map(\.id)
        let loops = cards.count >= 6

        return RolodexDeckContent(
            cards: cards,
            catalog: catalog,
            position: verticalPosition,
            activeIndex: activeIndex,
            cardWidth: vWidth,
            crossAxisSwipeX: crossAxisSwipeX,
            displayScale: displayScale,
            reduceMotion: reduceMotion,
            isDark: colorScheme == .dark,
            isDragging: isDraggingStage,
            loops: loops,
            landedSequence: landedSequence,
            landedDirection: landedDirection,
            landedCardID: landedCardID,
            namespace: ns,
            ambientColorForHex: { homeAmbientColor(for: $0) },
            isFavorite: { app.userData.isFavorite($0) },
            onTapHero: { card in
                Haptics.impact(.light, intensity: 0.6)
                app.openCard(card.id, siblings: siblings, sourceID: "home-\(card.id)")
            },
            onTapPeek: { targetIndex, delta in
                snapVertical(
                    to: targetIndex,
                    current: verticalPosition,
                    count: cards.count,
                    loops: loops,
                    directionHint: delta >= 0 ? 1 : -1
                )
            },
            onMenu: { action, card in
                app.handleMenu(action, card: card) { albumTarget = $0 }
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .local)
                .onChanged { value in
                    handleVerticalDragChanged(value, count: cards.count, verticalWidth: vWidth, loops: loops)
                }
                .onEnded { value in
                    handleVerticalDragEnded(value, count: cards.count, verticalWidth: vWidth, loops: loops)
                }
        )
    }

    // MARK: Borderless Editorial Placard (Fused to the hero card, no white brick)

    private func editorialPlacard(catalog: Catalog, card: Card, index: Int, total: Int, siblings: [String]) -> some View {
        let isFav = app.userData.isFavorite(card.id)
        let alternate = catalog.alternateTitle(for: card)
        let metaText: String = {
            var parts: [String] = []
            let titleText = catalog.displayTitle(for: card)
            if let issuer = catalog.issuerDisplayName(for: card),
               !card.needsIssuerPrefix,
               !titleText.localizedCaseInsensitiveContains(issuer) {
                parts.append(issuer)
            } else if let author = catalog.author(for: card),
                      !titleText.localizedCaseInsensitiveContains(author.name) {
                parts.append(author.name)
            }
            if let origin = card.origin {
                parts.append(origin.label)
            }
            parts.append(catalog.typeName(card.type))
            return parts.joined(separator: " · ")
        }()

        let placardTransition: AnyTransition = reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .offset(
                    x: scrollAxis == .horizontal ? CGFloat(landedDirection) * 14 : 0,
                    y: scrollAxis == .vertical ? CGFloat(landedDirection) * 10 : 0
                ).combined(with: .opacity),
                removal: .offset(
                    x: scrollAxis == .horizontal ? CGFloat(-landedDirection) * 10 : 0,
                    y: scrollAxis == .vertical ? CGFloat(-landedDirection) * 6 : 0
                ).combined(with: .opacity)
            )

        let titleAndMeta = Button {
            Haptics.impact(.light, intensity: 0.6)
            app.openCard(card.id, siblings: siblings, sourceID: "home-\(card.id)")
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(catalog.displayTitle(for: card))
                        .font(.system(size: 26, weight: .bold))
                        .tracking(-0.45)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .id("title-\(card.id)")
                        .transition(placardTransition)

                    if card.hasClean {
                        BadgeLabel(text: String(localized: "badge.clean"), tint: .accent)
                    }

                    Spacer(minLength: 6)

                    if total > 1 {
                        Button {
                            Haptics.selection()
                            showQuickJump = true
                        } label: {
                            HStack(spacing: 3) {
                                Text("\(index + 1) / \(total)")
                                    .font(.caption.weight(.medium).monospacedDigit())
                                    .contentTransition(.numericText())
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .opacity(0.65)
                            }
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .appGlassInteractiveSurface(in: Capsule())
                        }
                        .buttonStyle(ChipPressButtonStyle())
                        .layoutPriority(1)
                        .accessibilityLabel("home.quick_jump.a11y")
                        .accessibilityValue("\(index + 1) / \(total)")
                        .accessibilityIdentifier("homeQuickJumpButton")
                    }
                }

                if let alternate {
                    Text(alternate)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .id("alt-\(card.id)")
                        .transition(placardTransition)
                }

                Text(metaText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .padding(.top, alternate == nil ? 0 : 1)
                    .id("meta-\(card.id)")
                    .transition(placardTransition)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        let statsText: String = {
            if card.source == .cardentify {
                var parts: [String] = []
                if let sub = card.localizedSubtype { parts.append(sub) }
                if let bin = card.bins.first { parts.append("BIN \(bin)") }
                if parts.isEmpty { parts.append(card.source.displayName) }
                return parts.joined(separator: " · ")
            }
            return String(
                format: "%@ · %@",
                String(format: String(localized: "detail.stats.likes_format"), locale: .current, Formatters.compact(card.likeCount)),
                String(format: String(localized: "detail.stats.downloads_format"), locale: .current, Formatters.compact(card.downloadCount))
            )
        }()
        let statsRow = Text(verbatim: statsText)
            .font(.footnote.weight(.medium).monospacedDigit())
            .foregroundStyle(Theme.textTertiary)
            .lineLimit(1)
            .minimumScaleFactor(0.84)

        let actionsCluster = HStack(spacing: 8) {
            Button {
                let title = catalog.displayTitle(for: card)
                let now = app.userData.toggleFavorite(cardID: card.id, title: title)
                Haptics.favorite(isFavorited: now)
                app.showToast(
                    String(localized: now ? "toast.favorited" : "toast.unfavorited"),
                    symbol: now ? "heart.fill" : "heart.slash"
                )
            } label: {
                Image(systemName: isFav ? "heart.fill" : "heart")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(isFav ? Theme.accent : Theme.textPrimary)
                    .frame(width: 38, height: 38)
                    .appGlassInteractiveSurface(in: Circle())
                    .symbolEffect(.bounce, value: isFav)
            }
            .buttonStyle(IconPressButtonStyle())
            .accessibilityLabel(isFav ? "card.action.unfavorite" : "card.action.favorite")

            Button {
                Haptics.selection()
                albumTarget = card
            } label: {
                Image(systemName: "rectangle.stack.badge.plus")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 38, height: 38)
                    .appGlassInteractiveSurface(in: Circle())
            }
            .buttonStyle(IconPressButtonStyle())
            .accessibilityLabel("card.action.add_to_album_ellipsis")
        }

        return VStack(alignment: .leading, spacing: 14) {
            titleAndMeta

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    statsRow
                    actionsCluster
                }
            } else {
                HStack(alignment: .center, spacing: 8) {
                    statsRow
                    Spacer(minLength: 8)
                    actionsCluster
                }
            }
        }
        .animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion), value: card.id)
    }

    // MARK: Horizontal Gesture Handling

    private func handleHorizontalDragChanged(
        _ value: DragGesture.Value,
        count: Int,
        cardWidth: CGFloat,
        loops: Bool
    ) {
        guard count > 1 else { return }
        if dragStartPosition == nil {
            dragStartPosition = horizontalPosition
            lastDetentIndex = Int(round(horizontalPosition))
            didTriggerEdgeHaptic = false
            Haptics.prepareForDeckDrag()
            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                isDraggingStage = true
            }
        }
        guard let start = dragStartPosition else { return }

        let travelPerCard = max(cardWidth * 0.85, 220)
        var proposed = start - Double(value.translation.width / travelPerCard)
        if !loops {
            let maxIdx = Double(count - 1)
            let beyondEdge = proposed < -0.08 || proposed > maxIdx + 0.08
            if beyondEdge {
                if !didTriggerEdgeHaptic {
                    Haptics.edgeBounce()
                    didTriggerEdgeHaptic = true
                }
            } else if proposed >= 0 && proposed <= maxIdx {
                didTriggerEdgeHaptic = false
            }

            if proposed < 0 {
                proposed *= 0.28
            } else if proposed > maxIdx {
                proposed = maxIdx + (proposed - maxIdx) * 0.28
            }
        }

        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            horizontalPosition = proposed
        }

        let currentDetent = Int(round(proposed))
        if currentDetent != lastDetentIndex {
            let withinBounds = loops || (currentDetent >= 0 && currentDetent < count)
            if withinBounds {
                Haptics.cardDetent()
            }
            lastDetentIndex = currentDetent
        }
    }

    private func handleHorizontalDragEnded(
        _ value: DragGesture.Value,
        count: Int,
        cardWidth: CGFloat,
        loops: Bool
    ) {
        defer {
            dragStartPosition = nil
            didTriggerEdgeHaptic = false
            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                isDraggingStage = false
            }
        }
        guard count > 1 else { return }

        let start = dragStartPosition ?? horizontalPosition
        let travelPerCard = max(cardWidth * 0.85, 220)
        let rawTarget = start - Double(value.predictedEndTranslation.width / travelPerCard)
        let current = horizontalPosition

        var target = round(min(max(rawTarget, current - 2.0), current + 2.0))
        if !loops {
            target = min(max(target, 0), Double(count - 1))
        }

        let dir = target >= current ? 1 : -1
        let changed = Int(target) != Int(round(start))
        if changed {
            Haptics.cardSettle()
        } else if abs(current - start) > 0.12 {
            Haptics.impact(.soft, intensity: 0.35)
        }
        lastDetentIndex = Int(target)

        withAnimation(AppMotion.resolve(Animation.spring(duration: 0.44, bounce: 0.14), reduceMotion: reduceMotion)) {
            horizontalPosition = target
            if changed {
                landedDirection = dir
                landedSequence += 1
                let idx = normalizedIndex(Int(target), count: count)
                if let catalog = app.catalogStore.catalog {
                    let list = cards(for: deck, catalog: catalog)
                    landedCardID = list.indices.contains(idx) ? list[idx].id : nil
                } else {
                    landedCardID = nil
                }
            }
        }
    }

    private func snapHorizontal(to targetIndex: Int, current: Double, count: Int, loops: Bool, directionHint: Int) {
        guard count > 1 else { return }
        let delta = loops
            ? shortestSignedDelta(to: Double(targetIndex), from: current, count: count)
            : Double(targetIndex) - current
        let target = round(current + delta)
        Haptics.cardSettle()
        lastDetentIndex = Int(target)
        withAnimation(AppMotion.resolve(Animation.spring(duration: 0.46, bounce: 0.14), reduceMotion: reduceMotion)) {
            horizontalPosition = target
            landedDirection = directionHint
            landedSequence += 1
            if let catalog = app.catalogStore.catalog {
                let list = cards(for: deck, catalog: catalog)
                let idx = normalizedIndex(Int(target), count: list.count)
                landedCardID = list.indices.contains(idx) ? list[idx].id : nil
            }
        }
    }

    // MARK: Vertical Gesture Handling

    private func handleVerticalDragChanged(
        _ value: DragGesture.Value,
        count: Int,
        verticalWidth: CGFloat,
        loops: Bool
    ) {
        guard count > 1 else { return }
        let dx = value.translation.width
        let dy = value.translation.height

        if lockedGestureAxis == .none && hypot(dx, dy) > 8 {
            lockedGestureAxis = abs(dx) > abs(dy) * 1.25 ? .horizontal : .vertical
            didCrossHorizontalThreshold = false
            didTriggerEdgeHaptic = false
            Haptics.prepareForDeckDrag()
            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                isDraggingStage = true
            }
        }

        if lockedGestureAxis == .horizontal {
            let atEdge = !loops && ((dx > 0 && verticalPosition <= 0.01) || (dx < 0 && verticalPosition >= Double(count - 1) - 0.01))
            if atEdge && abs(dx) > 22 && !didTriggerEdgeHaptic {
                Haptics.edgeBounce()
                didTriggerEdgeHaptic = true
            } else if !atEdge {
                let crossed = abs(dx) > 55
                if crossed != didCrossHorizontalThreshold {
                    if crossed { Haptics.thresholdCross() }
                    didCrossHorizontalThreshold = crossed
                }
            }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                crossAxisSwipeX = atEdge ? dx * 0.25 : dx
            }
            return
        }

        if dragStartPosition == nil {
            dragStartPosition = verticalPosition
            lastDetentIndex = Int(round(verticalPosition))
        }
        guard let start = dragStartPosition else { return }

        let pointsPerCard = max(58, (verticalWidth / CardAspect.ratio) * 0.36)
        var clampedProposed = start - Double(dy / pointsPerCard)
        if !loops {
            let maxIdx = Double(count - 1)
            let beyondEdge = clampedProposed < -0.08 || clampedProposed > maxIdx + 0.08
            if beyondEdge {
                if !didTriggerEdgeHaptic {
                    Haptics.edgeBounce()
                    didTriggerEdgeHaptic = true
                }
            } else if clampedProposed >= 0 && clampedProposed <= maxIdx {
                didTriggerEdgeHaptic = false
            }

            if clampedProposed < 0 {
                clampedProposed *= 0.28
            } else if clampedProposed > maxIdx {
                clampedProposed = maxIdx + (clampedProposed - maxIdx) * 0.28
            }
        }

        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            verticalPosition = clampedProposed
        }

        let currentDetent = Int(round(clampedProposed))
        if currentDetent != lastDetentIndex {
            let withinBounds = loops || (currentDetent >= 0 && currentDetent < count)
            if withinBounds {
                Haptics.cardDetent()
            }
            lastDetentIndex = currentDetent
        }
    }

    private func handleVerticalDragEnded(
        _ value: DragGesture.Value,
        count: Int,
        verticalWidth: CGFloat,
        loops: Bool
    ) {
        let activeDragAxis = lockedGestureAxis
        defer {
            dragStartPosition = nil
            lockedGestureAxis = .none
            didTriggerEdgeHaptic = false
            didCrossHorizontalThreshold = false
            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                isDraggingStage = false
            }
        }
        guard count > 1 else {
            withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                crossAxisSwipeX = 0
            }
            return
        }

        if activeDragAxis == .horizontal {
            let dx = value.translation.width
            let predictedX = value.predictedEndTranslation.width
            if abs(dx) > 55 || abs(predictedX) > 150 {
                let step = dx < 0 ? 1 : -1
                let proposed = Int(round(verticalPosition)) + step
                if !loops && (proposed < 0 || proposed >= count) {
                    Haptics.edgeBounce()
                    withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                        crossAxisSwipeX = 0
                    }
                    return
                }
                let targetIdx = normalizedIndex(proposed, count: count)
                withAnimation(AppMotion.resolve(Animation.spring(duration: 0.44, bounce: 0.16), reduceMotion: reduceMotion)) {
                    crossAxisSwipeX = 0
                }
                snapVertical(to: targetIdx, current: verticalPosition, count: count, loops: loops, directionHint: step)
            } else {
                if abs(dx) > 18 {
                    Haptics.impact(.soft, intensity: 0.35)
                }
                withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                    crossAxisSwipeX = 0
                }
            }
            return
        }

        let start = dragStartPosition ?? verticalPosition
        let pointsPerCard = max(58, (verticalWidth / CardAspect.ratio) * 0.36)
        let rawTarget = start - Double(value.predictedEndTranslation.height / pointsPerCard)
        let current = verticalPosition

        let maxJump = 6.0
        var target = round(min(max(rawTarget, current - maxJump), current + maxJump))
        if !loops {
            target = min(max(target, 0), Double(count - 1))
        }

        let dir = target >= current ? 1 : -1
        let changed = Int(target) != Int(round(start))
        if changed {
            Haptics.cardSettle()
        } else if abs(current - start) > 0.12 {
            Haptics.impact(.soft, intensity: 0.35)
        }
        lastDetentIndex = Int(target)

        withAnimation(AppMotion.resolve(Animation.spring(duration: 0.44, bounce: 0.16), reduceMotion: reduceMotion)) {
            verticalPosition = target
            if changed {
                landedDirection = dir
                landedSequence += 1
                let idx = normalizedIndex(Int(target), count: count)
                if let catalog = app.catalogStore.catalog {
                    let list = cards(for: deck, catalog: catalog)
                    landedCardID = list.indices.contains(idx) ? list[idx].id : nil
                } else {
                    landedCardID = nil
                }
            }
        }
    }

    private func snapVertical(to targetIndex: Int, current: Double, count: Int, loops: Bool, directionHint: Int) {
        guard count > 1 else { return }
        let delta = loops
            ? shortestSignedDelta(to: Double(targetIndex), from: current, count: count)
            : Double(targetIndex) - current
        let target = round(current + delta)
        Haptics.cardSettle()
        lastDetentIndex = Int(target)
        withAnimation(AppMotion.resolve(Animation.spring(duration: 0.46, bounce: 0.16), reduceMotion: reduceMotion)) {
            verticalPosition = target
            landedDirection = directionHint
            landedSequence += 1
            if let catalog = app.catalogStore.catalog {
                let list = cards(for: deck, catalog: catalog)
                let idx = normalizedIndex(Int(target), count: list.count)
                landedCardID = list.indices.contains(idx) ? list[idx].id : nil
            }
        }
    }

    // MARK: Empty Favorites

    private var emptyFavoritesView: some View {
        EmptyStateView(
            systemImage: "heart",
            title: String(localized: "home.empty.favorites.title"),
            message: String(localized: "home.empty.favorites.message")
        ) {
            Button(String(localized: "home.empty.back_to_featured")) {
                Haptics.selection()
                withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                    deck = .featured
                    verticalPosition = 0
                    horizontalPosition = 0
                    lastDetentIndex = 0
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accentFill)
        }
    }

    // MARK: Helpers

    private func cards(for deck: Deck, catalog: Catalog) -> [Card] {
        switch deck {
        case .featured:
            return catalog.featuredCards
        case .popular:
            return cachedPopular.isEmpty
                ? Array(catalog.cards.sorted { $0.downloadCount > $1.downloadCount }.prefix(24))
                : cachedPopular
        case .latest:
            return catalog.latestCards
        case .cardentify:
            return Array(catalog.cardentifyCards.prefix(30))
        case .favorites:
            return app.userData.favorites.compactMap { catalog.card($0.cardID) }
        }
    }

    private func setScrollAxis(_ newAxis: HomeScrollAxis) {
        guard newAxis != scrollAxis else { return }
        Haptics.selection()
        if let catalog = app.catalogStore.catalog {
            let count = cards(for: deck, catalog: catalog).count
            if newAxis == .horizontal {
                let idx = normalizedIndex(Int(round(verticalPosition)), count: count)
                horizontalPosition = Double(idx)
                lastDetentIndex = idx
            } else {
                let idx = normalizedIndex(Int(round(horizontalPosition)), count: count)
                verticalPosition = Double(idx)
                lastDetentIndex = idx
            }
        }
        withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
            crossAxisSwipeX = 0
            app.setHomeScrollAxis(newAxis)
        }
    }

    private func switchDeck(to newDeck: Deck, catalog: Catalog) {
        guard newDeck != deck else { return }
        Haptics.cardSwitch()
        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
            deck = newDeck
            verticalPosition = 0
            horizontalPosition = 0
            lastDetentIndex = 0
            landedSequence += 1
            landedCardID = cards(for: newDeck, catalog: catalog).first?.id
        }
        let targetCards = cards(for: newDeck, catalog: catalog)
        if !targetCards.isEmpty {
            prefetchAround(index: 0, in: targetCards)
        }
    }

    private func applyPendingHomeRequest(catalog: Catalog) {
        if let deckParam = app.router.homeDeckRequest {
            app.router.homeDeckRequest = nil
            if let targetDeck = Deck(rawValue: deckParam) {
                deck = targetDeck
                verticalPosition = 0
                horizontalPosition = 0
                lastDetentIndex = 0
            }
        }
        if let reqIndex = app.router.homeCardIndexRequest {
            app.router.homeCardIndexRequest = nil
            let list = cards(for: deck, catalog: catalog)
            if !list.isEmpty {
                let clamped = normalizedIndex(reqIndex, count: list.count)
                verticalPosition = Double(clamped)
                horizontalPosition = Double(clamped)
                lastDetentIndex = clamped
                landedCardID = list[clamped].id
            }
        }
        if app.router.homeQuickJumpRequest {
            app.router.homeQuickJumpRequest = false
            let list = cards(for: deck, catalog: catalog)
            if list.count > 1 {
                showQuickJump = true
            }
        }
    }

    private func jumpToCard(at targetIndex: Int, count: Int) {
        guard count > 1 else { return }
        if scrollAxis == .horizontal {
            let loops = count >= 5
            let current = horizontalPosition
            let dir = targetIndex >= normalizedIndex(Int(round(current)), count: count) ? 1 : -1
            snapHorizontal(to: targetIndex, current: current, count: count, loops: loops, directionHint: dir)
        } else {
            let loops = count >= 6
            let current = verticalPosition
            let dir = targetIndex >= normalizedIndex(Int(round(current)), count: count) ? 1 : -1
            snapVertical(to: targetIndex, current: current, count: count, loops: loops, directionHint: dir)
        }
    }

    private func prefetchAround(index: Int, in cards: [Card]) {
        guard !cards.isEmpty else { return }
        let radius = min(7, cards.count)
        var seen = Set<String>()
        var keys: [ImageKey] = []
        let heroVariant = CardAspect.variant(forPixelWidth: activeCardWidth(for: stageSize) * displayScale)
        for step in -radius...radius {
            let idx = normalizedIndex(index + step, count: cards.count)
            let card = cards[idx]
            if seen.insert(card.id).inserted {
                let variant: ImageVariant = abs(step) <= 1 ? heroVariant : .w640
                keys.append(ImageKey(card: card, variant: variant))
            }
        }
        if !keys.isEmpty {
            Task { await ImagePipeline.shared.prefetch(keys) }
        }
    }
}

// MARK: - Math Helpers

private func normalizedIndex(_ raw: Int, count: Int) -> Int {
    guard count > 0 else { return 0 }
    let mod = raw % count
    return mod < 0 ? mod + count : mod
}

private func shortestSignedDelta(to target: Double, from origin: Double, count: Int) -> Double {
    guard count > 0 else { return 0 }
    let n = Double(count)
    var d = (target - origin).truncatingRemainder(dividingBy: n)
    if d > n / 2 { d -= n }
    if d < -n / 2 { d += n }
    return d
}

// MARK: - Quick Jump & Random Wander Sheet

private struct HomeQuickJumpSheet: View {
    let deckTitle: String
    let cards: [Card]
    let catalog: Catalog
    let activeIndex: Int
    let onSelect: @MainActor (Int) -> Void
    let onRandomCard: @MainActor () -> Void
    let onWander: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private let columns = [
        GridItem(.flexible(), spacing: 12, alignment: .top),
        GridItem(.flexible(), spacing: 12, alignment: .top),
        GridItem(.flexible(), spacing: 12, alignment: .top),
    ]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("home.quick_jump.hint")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, Theme.editorialMargin)

                        HStack(spacing: 10) {
                            Button {
                                Haptics.cardSwitch()
                                onRandomCard()
                            } label: {
                                Label("home.quick_jump.random_pick", systemImage: "die.face.5")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 38)
                                    .background(Theme.surfaceMuted, in: Capsule())
                            }
                            .buttonStyle(ChipPressButtonStyle())

                            Button {
                                Haptics.impact(.soft, intensity: 0.6)
                                onWander()
                            } label: {
                                Label("discover.wander", systemImage: "shuffle")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.onAccentFill)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 38)
                                    .background(Theme.accentFill, in: Capsule())
                            }
                            .buttonStyle(ChipPressButtonStyle())
                        }
                        .padding(.horizontal, Theme.editorialMargin)

                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(Array(cards.enumerated()), id: \.element.id) { idx, card in
                                let isActive = idx == activeIndex
                                Button {
                                    Haptics.cardSwitch()
                                    onSelect(idx)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        RemoteCardImage(card: card, variant: .w480, cornerRadius: 8, showsRing: false)
                                            .overlay {
                                                CardSpecularRim(cornerRadius: 8, isDark: colorScheme == .dark, lineWidth: 0.5)
                                            }
                                            .overlay {
                                                if isActive {
                                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                        .strokeBorder(Theme.accent, lineWidth: 2)
                                                }
                                            }
                                            .overlay(alignment: .topLeading) {
                                                Text("\(idx + 1)")
                                                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                                                    .foregroundStyle(isActive ? Theme.onAccentFill : .white)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 2)
                                                    .background(
                                                        isActive ? Theme.accentFill : Color.black.opacity(0.55),
                                                        in: Capsule()
                                                    )
                                                    .padding(5)
                                            }
                                            .shadow(color: isActive ? Theme.accent.opacity(0.22) : .clear, radius: 5, x: 0, y: 2)

                                        Text(catalog.displayTitle(for: card))
                                            .font(.caption2.weight(isActive ? .semibold : .regular))
                                            .foregroundStyle(isActive ? Theme.accent : Theme.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(CardPressButtonStyle(pressedScale: 0.94))
                                .id(idx)
                            }
                        }
                        .padding(.horizontal, Theme.editorialMargin)
                        .padding(.bottom, 24)
                    }
                    .padding(.top, 4)
                }
                .softTopNavigationEdge()
                .scrollIndicators(.hidden)
                .onAppear {
                    proxy.scrollTo(activeIndex, anchor: .center)
                }
            }
            .background(Theme.bgBase.ignoresSafeArea())
            .navigationTitle(deckTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton(style: .close) {
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Animatable Horizontal Gallery Carousel

/// Level, centered hero artwork flanked by 3D-angled peeking neighbors.
/// Continuous `position` drives 1:1 dragging, velocity flick snapping, and live gloss sheen.
private struct GalleryCarouselContent: View, @preconcurrency Animatable {
    let cards: [Card]
    let catalog: Catalog
    var position: Double
    let activeIndex: Int
    let cardWidth: CGFloat
    let stageWidth: CGFloat
    let displayScale: CGFloat
    let reduceMotion: Bool
    let isDark: Bool
    let isDragging: Bool
    let loops: Bool
    let landedSequence: Int
    let landedDirection: Int
    let landedCardID: String?
    let namespace: Namespace.ID
    let ambientColorForHex: (String?) -> Color
    let isFavorite: (String) -> Bool
    let onTapHero: @MainActor (Card) -> Void
    let onTapNeighbor: @MainActor (Int, Double) -> Void
    let onMenu: @MainActor (CardMenuAction, Card) -> Void

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    private var cornerRadius: CGFloat { CardAspect.detailCorner(for: cardWidth) }

    var body: some View {
        let count = cards.count
        let visibleSlots: [(index: Int, card: Card, delta: Double)] = {
            var slots: [(Int, Card, Double)] = []
            slots.reserveCapacity(5)
            if loops {
                let centerInt = Int(round(position))
                for offset in -2...2 {
                    let raw = centerInt + offset
                    let idx = normalizedIndex(raw, count: count)
                    let delta = Double(raw) - position
                    if abs(delta) <= 2.35 {
                        slots.append((idx, cards[idx], delta))
                    }
                }
            } else {
                for (idx, card) in cards.enumerated() {
                    let delta = Double(idx) - position
                    if abs(delta) <= 2.35 {
                        slots.append((idx, card, delta))
                    }
                }
            }
            return slots
        }()

        ZStack {
            ForEach(visibleSlots, id: \.card.id) { slot in
                carouselCard(slot.card, index: slot.index, delta: slot.delta)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func carouselCard(_ card: Card, index: Int, delta: Double) -> some View {
        let absD = abs(delta)
        let clampedD = min(absD, 2.0)
        let focus = max(0.0, 1.0 - min(absD, 1.0))
        let sign: CGFloat = delta >= 0 ? 1 : -1
        let isHero = index == activeIndex && absD < 0.45

        let neighborScale: CGFloat = 0.86
        let grabLift: CGFloat = (isDragging && !reduceMotion) ? CGFloat(focus * 0.018) : 0
        let scale: CGFloat = max(0.75, 1.0 - CGFloat(clampedD) * (1.0 - neighborScale)) + grabLift
        // Clean 10 pt gallery gap between hero edge and peeking neighbor edge on phone.
        let spacingStep = cardWidth * (1.0 + neighborScale) * 0.5 + (stageWidth >= 600 ? 22 : 10)
        let offsetX: CGFloat = sign * spacingStep * CGFloat(absD)
        let offsetY: CGFloat = reduceMotion ? 0 : CGFloat(pow(min(absD, 1.8), 1.35)) * 10
        let tiltY: Double = reduceMotion ? 0 : (-delta * 12.5).clamped(to: -19...19)
        let rollZ: Double = reduceMotion ? 0 : (-delta * 1.4).clamped(to: -2.8...2.8)
        let tiltAnchor: UnitPoint = delta >= 0 ? .leading : .trailing
        let opacity: Double = absD <= 1.2
            ? (1.0 - absD * 0.32)
            : max(0.0, 0.62 - (absD - 1.2) * 0.72)

        let dragTilt = CGSize(
            width: absD < 0.88 ? clampTilt(CGFloat(-delta) * 1.35) : 0,
            height: 0
        )
        let variant = absD <= 1.2 ? CardAspect.variant(forPixelWidth: cardWidth * displayScale) : .w640
        let ambientColor = ambientColorForHex(card.dominantColorHex)

        return RemoteCardImage(card: card, variant: variant, cornerRadius: cornerRadius, showsRing: false)
            .overlay {
                if absD < 0.88 {
                    CardEffectsOverlay(
                        effect: .gloss,
                        tilt: dragTilt,
                        isDarkCard: AmbientTint.isDarkCard(card.dominantColorHex),
                        cornerRadius: cornerRadius
                    )
                }
                if isHero {
                    CardSwitchSheenOverlay(
                        trigger: landedSequence,
                        direction: landedDirection,
                        effect: .gloss,
                        isDarkCard: AmbientTint.isDarkCard(card.dominantColorHex),
                        cornerRadius: cornerRadius,
                        fireOnAppear: landedSequence > 0 && landedCardID == card.id
                    )
                }
            }
            .overlay {
                CardSpecularRim(
                    cornerRadius: cornerRadius,
                    isDark: isDark,
                    lineWidth: 0.6 + focus * 0.25
                )
            }
            .frame(width: cardWidth)
            .shadow(
                color: .black.opacity(isDark ? (0.24 + focus * 0.22) : (0.06 + focus * 0.06)),
                radius: 6 + CGFloat(focus) * (isDragging ? 10 : 7),
                x: 0,
                y: 3 + CGFloat(focus) * (isDragging ? 5 : 3)
            )
            .shadow(
                color: ambientColor.opacity((isDark ? 0.10 : 0.07) + focus * (isDark ? 0.34 : 0.25)),
                radius: 12 + CGFloat(focus) * 20,
                x: 0,
                y: 8 + CGFloat(focus) * 11
            )
            .scaleEffect(scale)
            .rotationEffect(.degrees(rollZ))
            .rotation3DEffect(.degrees(tiltY), axis: (x: 0, y: 1, z: 0), anchor: tiltAnchor, perspective: 0.44)
            .offset(x: offsetX, y: offsetY)
            .opacity(opacity)
            .zIndex(100.0 - absD * 10.0)
            .zoomTransitionSource(id: "home-\(card.id)", in: namespace)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onTapGesture {
                if isHero {
                    onTapHero(card)
                } else {
                    onTapNeighbor(index, delta)
                }
            }
            .contextMenu {
                cardContextMenu(card: card, isFavorite: isFavorite(card.id), onMenu: onMenu)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(catalog.displayTitle(for: card))
            .accessibilityHint(
                isHero
                    ? String(localized: "home.card.a11y_hint_hero_horizontal")
                    : String(localized: "home.card.a11y_hint_peek")
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(isHero ? "homeHeroCard" : "homePeekCard")
    }
}

// MARK: - Animatable Vertical Rolodex Stack Layout

private struct RolodexDeckContent: View, @preconcurrency Animatable {
    let cards: [Card]
    let catalog: Catalog
    var position: Double
    let activeIndex: Int
    let cardWidth: CGFloat
    let crossAxisSwipeX: CGFloat
    let displayScale: CGFloat
    let reduceMotion: Bool
    let isDark: Bool
    let isDragging: Bool
    let loops: Bool
    let landedSequence: Int
    let landedDirection: Int
    let landedCardID: String?
    let namespace: Namespace.ID
    let ambientColorForHex: (String?) -> Color
    let isFavorite: (String) -> Bool
    let onTapHero: @MainActor (Card) -> Void
    let onTapPeek: @MainActor (Int, Double) -> Void
    let onMenu: @MainActor (CardMenuAction, Card) -> Void

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    private static let scaleStops: [CGFloat] = [1.00, 0.92, 0.84, 0.77]
    private static let peekStops: [CGFloat]  = [0.00, 0.125, 0.222, 0.295]

    private var heroHeight: CGFloat { cardWidth / CardAspect.ratio }
    private var cornerRadius: CGFloat { CardAspect.detailCorner(for: cardWidth) }

    var body: some View {
        let count = cards.count
        let visibleSlots: [(index: Int, card: Card, delta: Double)] = {
            var slots: [(Int, Card, Double)] = []
            slots.reserveCapacity(7)
            if loops {
                let centerInt = Int(round(position))
                let maxWindow = min(2, (count - 1) / 2)
                let start = -maxWindow
                let end = min(2, count - 1 - maxWindow)
                for offset in start...end {
                    let raw = centerInt + offset
                    let idx = normalizedIndex(raw, count: count)
                    let delta = Double(raw) - position
                    if abs(delta) <= 2.45 {
                        slots.append((idx, cards[idx], delta))
                    }
                }
            } else {
                for (idx, card) in cards.enumerated() {
                    let delta = Double(idx) - position
                    if abs(delta) <= 2.45 {
                        slots.append((idx, card, delta))
                    }
                }
            }
            return slots
        }()

        ZStack {
            ForEach(visibleSlots, id: \.card.id) { slot in
                cardLayer(slot.card, index: slot.index, delta: slot.delta)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cardLayer(_ card: Card, index: Int, delta: Double) -> some View {
        let absD = abs(delta)
        let focus = max(0.0, 1.0 - min(absD, 1.0))
        let sign: CGFloat = delta >= 0 ? 1 : -1
        let grabLift: CGFloat = (isDragging && !reduceMotion) ? CGFloat(focus * 0.015) : 0
        let scale = interpolate(absD, in: Self.scaleStops) + grabLift
        let outerPeek = interpolate(absD, in: Self.peekStops)
        let offsetY = sign * heroHeight * (0.5 + outerPeek - 0.5 * scale)
        let opacity: Double = absD <= 1.2 ? (1.0 - absD * 0.10) : max(0, 0.88 - (absD - 1.2) * 0.52)
        let tiltX: Double = reduceMotion ? 0 : (-delta * 6.0).clamped(to: -15...15)
        let isHero = index == activeIndex && absD < 0.45

        let swipeX: CGFloat = isHero ? crossAxisSwipeX * 0.42 : 0
        let crossCommitted = isHero && abs(crossAxisSwipeX) > 55 && !reduceMotion
        let swipeTiltY: Double = (isHero && !reduceMotion)
            ? Double(crossAxisSwipeX / 22).clamped(to: -16...16)
            : 0
        let swipeRollZ: Double = (isHero && !reduceMotion)
            ? Double(crossAxisSwipeX / 80).clamped(to: -4.5...4.5)
            : 0
        let liveTilt = CGSize(
            width: isHero ? clampTilt(crossAxisSwipeX / 110) : 0,
            height: absD < 0.90 ? clampTilt(CGFloat(-delta) * 1.25) : 0
        )

        let variant = absD <= 1.2 ? CardAspect.variant(forPixelWidth: cardWidth * displayScale) : .w640
        let brightnessDrop: Double = -min(absD, 3.5) * 0.022
        let ambientColor = ambientColorForHex(card.dominantColorHex)

        return RemoteCardImage(card: card, variant: variant, cornerRadius: cornerRadius, showsRing: false)
            .brightness(brightnessDrop)
            .overlay {
                if absD < 0.90 {
                    CardEffectsOverlay(
                        effect: .gloss,
                        tilt: liveTilt,
                        isDarkCard: AmbientTint.isDarkCard(card.dominantColorHex),
                        cornerRadius: cornerRadius
                    )
                }
                if isHero {
                    CardSwitchSheenOverlay(
                        trigger: landedSequence,
                        direction: landedDirection,
                        effect: .gloss,
                        isDarkCard: AmbientTint.isDarkCard(card.dominantColorHex),
                        cornerRadius: cornerRadius,
                        fireOnAppear: landedSequence > 0 && landedCardID == card.id
                    )
                }
            }
            .overlay {
                CardSpecularRim(cornerRadius: cornerRadius, isDark: isDark, lineWidth: 0.55 + focus * 0.30)
            }
            .frame(width: cardWidth)
            .shadow(
                color: .black.opacity(isDark ? (0.28 + focus * 0.16) : (0.08 + focus * 0.05)),
                radius: max(5, 9 + CGFloat(focus) * (isDragging ? 8 : 5) - CGFloat(absD) * 0.8),
                x: 0,
                y: max(2, 4 + CGFloat(focus) * (isDragging ? 5 : 3) - CGFloat(absD) * 0.5)
            )
            .shadow(
                color: ambientColor.opacity(focus * (isDark ? 0.38 : 0.26)),
                radius: CGFloat(focus) * 28,
                x: 0,
                y: CGFloat(focus) * 16
            )
            .scaleEffect(scale * (crossCommitted ? 1.018 : 1.0))
            .rotationEffect(.degrees(swipeRollZ))
            .rotation3DEffect(.degrees(tiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.42)
            .rotation3DEffect(.degrees(swipeTiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .offset(x: swipeX, y: offsetY)
            .opacity(opacity)
            .zIndex(100.0 - absD * 10.0)
            .zoomTransitionSource(id: "home-\(card.id)", in: namespace)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onTapGesture {
                if isHero {
                    onTapHero(card)
                } else {
                    onTapPeek(index, delta)
                }
            }
            .contextMenu {
                cardContextMenu(card: card, isFavorite: isFavorite(card.id), onMenu: onMenu)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(catalog.displayTitle(for: card))
            .accessibilityHint(
                isHero
                    ? String(localized: "home.card.a11y_hint_hero")
                    : String(localized: "home.card.a11y_hint_peek")
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(isHero ? "homeHeroCard" : "homePeekCard")
    }

    private func interpolate(_ distance: Double, in table: [CGFloat]) -> CGFloat {
        guard !table.isEmpty else { return 0 }
        let clamped = min(max(distance, 0), Double(table.count - 1))
        let lo = Int(floor(clamped))
        let hi = min(lo + 1, table.count - 1)
        let frac = CGFloat(clamped - Double(lo))
        return table[lo] + (table[hi] - table[lo]) * frac
    }
}

@MainActor
@ViewBuilder
private func cardContextMenu(
    card: Card,
    isFavorite: Bool,
    onMenu: @escaping @MainActor (CardMenuAction, Card) -> Void
) -> some View {
    Button {
        onMenu(.toggleFavorite, card)
    } label: {
        Label(isFavorite ? "card.action.unfavorite" : "card.action.favorite",
              systemImage: isFavorite ? "heart.slash" : "heart")
    }
    Button {
        onMenu(.addToAlbum, card)
    } label: {
        Label("card.action.add_to_album_ellipsis", systemImage: "rectangle.stack.badge.plus")
    }
    Divider()
    Button {
        onMenu(.copyTitle, card)
    } label: {
        Label("card.action.copy_title", systemImage: "doc.on.doc")
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
