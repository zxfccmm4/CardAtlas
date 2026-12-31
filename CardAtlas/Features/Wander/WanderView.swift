import SwiftUI

/// Full-screen random card deck: the prefetched next card waits behind the active card.
/// Drag left/right to fling with momentum, drag down to dismiss interactively, tap to toggle info.
struct WanderView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Pool: String, CaseIterable, Identifiable {
        case all, favorites
        var id: String { rawValue }
        func label(totalCount: Int) -> String {
            self == .all
                ? String(format: String(localized: "discover.all_cards_format"), locale: .current, totalCount.formatted(.number.locale(.current)))
                : String(localized: "filter.favorites_only")
        }
    }

    @State private var pool: Pool = .all
    @State private var currentID: String?
    @State private var nextID: String?
    @State private var history: [String] = []
    @State private var recent: [String] = []
    @State private var showInfo = true
    @State private var sharePayload: SharePayload?
    @State private var width: CGFloat = 393
    @State private var dragOffset: CGSize = .zero
    @State private var dragAxis: DragAxis = .none
    @State private var isTransitioning = false
    @State private var switchSequence: Int = 0
    @State private var switchDirection: Int = 1

    enum DragAxis { case none, horizontal, down }

    var body: some View {
        CatalogGate { catalog in
            GeometryReader { geo in
                ZStack {
                    Theme.immersiveBackground
                        .opacity(1 - dismissProgress * 0.65)
                        .ignoresSafeArea()
                    if let id = currentID, let card = catalog.card(id) {
                        cardDeckStage(catalog: catalog, card: card)
                    } else {
                        emptyPool
                    }
                    if showInfo, let id = currentID, let card = catalog.card(id) {
                        infoOverlay(catalog: catalog, card: card)
                            .opacity(1 - dismissProgress * 1.4)
                            .transition(.opacity)
                    }
                }
                .onAppear { width = geo.size.width }
                .onChange(of: geo.size.width) { _, new in width = new }
            }
            .environment(\.colorScheme, .dark)
            .statusBarHidden(true)
            .onAppear { startIfNeeded() }
            .sheet(item: $sharePayload) { payload in
                ActivityView(items: payload.items)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private var cardWidth: CGFloat { max(160, width * 0.88) }
    private var radius: CGFloat { CardAspect.detailCorner(for: cardWidth) }

    private var horizProgress: CGFloat {
        guard dragAxis == .horizontal else { return 0 }
        return min(abs(dragOffset.width) / 180, 1)
    }

    private var dismissProgress: CGFloat {
        guard dragAxis == .down else { return 0 }
        return min(max(dragOffset.height / 240, 0), 1)
    }

    private func cardDeckStage(catalog: Catalog, card: Card) -> some View {
        let variant = CardAspect.variant(forPixelWidth: cardWidth * displayScale)
        let backCard = nextID.flatMap { catalog.card($0) }
        let backScale = 0.93 + horizProgress * 0.07
        let backOffsetY = 14 - horizProgress * 14
        let backOpacity = 0.68 + horizProgress * 0.32

        return ZStack {
            RadialGradient(
                colors: [AmbientTint.color(for: card.dominantColorHex).opacity(0.36), .clear],
                center: .center,
                startRadius: 20,
                endRadius: 480
            )
            .opacity(1 - dismissProgress * 0.85)
            .ignoresSafeArea()
            .animation(AppMotion.resolve(AppMotion.ambient, reduceMotion: reduceMotion), value: card.id)

            ZStack {
                if let backCard {
                    RemoteCardImage(card: backCard, variant: variant, cornerRadius: radius, showsRing: false)
                        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                        .frame(width: cardWidth)
                        .brightness(-0.18 + Double(horizProgress) * 0.18)
                        .scaleEffect(backScale)
                        .offset(y: backOffsetY)
                        .opacity(backOpacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                RemoteCardImage(card: card, variant: variant, cornerRadius: radius, showsRing: false)
                    .overlay {
                        CardSwitchSheenOverlay(
                            trigger: switchSequence,
                            direction: switchDirection,
                            effect: .gloss,
                            isDarkCard: AmbientTint.isDarkCard(card.dominantColorHex),
                            cornerRadius: radius,
                            fireOnAppear: true
                        )
                    }
                    .compositingGroup()
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .frame(width: cardWidth)
                    .shadow(color: .black.opacity(0.62), radius: 28, x: 0, y: 16)
                    .rotationEffect(.degrees(reduceMotion || dragAxis != .horizontal ? 0 : Double(dragOffset.width / 28)))
                    .scaleEffect(1 - dismissProgress * 0.15)
                    .offset(dragOffset)
                    .id(card.id)
                    .onTapGesture {
                        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                            showInfo.toggle()
                        }
                    }
                    .gesture(dragGesture)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(format: String(localized: "wander.a11y_label_format"), locale: .current, catalog.displayTitle(for: card)))
                    .accessibilityHint("wander.a11y_hint")
                    .accessibilityAddTraits(.isButton)
            }
            .background {
                CardSwitchHaloOverlay(
                    trigger: switchSequence,
                    color: AmbientTint.color(for: card.dominantColorHex),
                    isDarkStage: true
                )
                .frame(width: cardWidth * 1.2, height: (cardWidth / CardAspect.ratio) * 1.35)
                .opacity(1 - dismissProgress * 0.85)
            }
        }
    }

    private var emptyPool: some View {
        VStack(spacing: 12) {
            Image(systemName: "heart.slash")
                .font(.largeTitle)
                .foregroundStyle(.white.opacity(0.6))
            Text(pool == .favorites ? "wander.empty.favorites_title" : "wander.empty.all_title")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            Text("wander.empty.message")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
            HStack(spacing: 10) {
                Button("nav.go_explore") {
                    dismiss()
                    app.router.selectedTab = .explore
                }
                .buttonStyle(.borderedProminent)
                Button("wander.see_all") {
                    pool = .all
                    startIfNeeded(force: true)
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
            .padding(.top, 6)
        }
    }

    private func infoOverlay(catalog: Catalog, card: Card) -> some View {
        let isFav = app.userData.isFavorite(card.id)
        return VStack {
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .appDarkGlassSurface(in: Circle())
                }
                .buttonStyle(IconPressButtonStyle())
                .accessibilityLabel("common.close")

                Spacer()

                Menu {
                    ForEach(Pool.allCases) { item in
                        Button {
                            Haptics.selection()
                            pool = item
                            history = []
                            recent = []
                            currentID = nil
                            nextID = nil
                            startIfNeeded(force: true)
                        } label: {
                            if item == pool {
                                Label(item.label(totalCount: catalog.count), systemImage: "checkmark")
                            } else {
                                Text(verbatim: item.label(totalCount: catalog.count))
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "shuffle")
                            .font(.caption)
                        Text(verbatim: pool.label(totalCount: catalog.count))
                            .font(.footnote.weight(.medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .appDarkGlassSurface(in: Capsule())
                }
                .accessibilityLabel(String(format: String(localized: "wander.pool_a11y_format"), locale: .current, pool.label(totalCount: catalog.count)))
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                Text(catalog.displayTitle(for: card))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if let issuer = catalog.issuerDisplayName(for: card) {
                        Text(issuer)
                        Text("·")
                    }
                    Text(catalog.typeName(card.type))
                    if card.likeCount > 0 {
                        Text("·")
                        Image(systemName: "heart")
                            .font(.caption2)
                        Text(Formatters.compact(card.likeCount)).monospacedDigit()
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.darkChromeMuted)

                HStack(spacing: 10) {
                    Button {
                        let title = catalog.displayTitle(for: card)
                        let now = app.userData.toggleFavorite(cardID: card.id, title: title)
                        Haptics.favorite(isFavorited: now)
                        app.showToast(String(localized: now ? "toast.favorited" : "toast.unfavorited"), symbol: now ? "heart.fill" : "heart.slash")
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isFav ? "heart.fill" : "heart")
                                .font(.footnote.weight(.semibold))
                                .symbolEffect(.bounce, value: isFav)
                            Text(isFav ? "card.state.favorited" : "card.action.favorite")
                                .font(.footnote.weight(.medium))
                        }
                        .foregroundStyle(isFav ? Theme.accent : .white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)
                        .appDarkGlassSurface(in: Capsule())
                    }
                    .buttonStyle(ChipPressButtonStyle())

                    wanderButton(symbol: "info.circle", label: String(localized: "wander.action.detail")) {
                        Haptics.selection()
                        let id = card.id
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            app.openCard(id)
                        }
                    }
                    wanderButton(symbol: "square.and.arrow.up", label: String(localized: "common.share")) {
                        Haptics.impact(.light, intensity: 0.65)
                        share(catalog: catalog, card: card)
                    }
                    Spacer()
                }
                .padding(.top, 2)

                Text("wander.hint")
                    .font(.caption2)
                    .foregroundStyle(Theme.darkChromeHint)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    private func wanderButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.footnote.weight(.semibold))
                Text(label)
                    .font(.footnote.weight(.medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .appDarkGlassSurface(in: Capsule())
        }
        .buttonStyle(ChipPressButtonStyle())
    }

    // MARK: Navigation / random picking

    private func startIfNeeded(force: Bool = false) {
        guard force || currentID == nil else { return }
        guard let catalog = app.catalogStore.catalog else { return }
        let ids = poolIDs(catalog)
        guard !ids.isEmpty else {
            currentID = nil
            nextID = nil
            return
        }
        currentID = ids.randomElement()
        prepareNext()
    }

    private func prepareNext() {
        let candidate = pickNext()
        nextID = candidate
        guard let candidate, let card = app.catalogStore.catalog?.card(candidate) else { return }
        let key = ImageKey(card: card, variant: CardAspect.variant(forPixelWidth: cardWidth * displayScale))
        Task { await ImagePipeline.shared.prefetch([key]) }
    }

    private func poolIDs(_ catalog: Catalog) -> [String] {
        switch pool {
        case .all: return catalog.allIDs
        case .favorites: return app.userData.favorites.map(\.cardID)
        }
    }

    private func pickNext() -> String? {
        guard let catalog = app.catalogStore.catalog else { return nil }
        let ids = poolIDs(catalog)
        let excluded = Set(recent.suffix(12) + [currentID, nextID].compactMap { $0 })
        let candidates = ids.filter { !excluded.contains($0) }
        return (candidates.isEmpty ? ids : candidates).randomElement()
    }

    private func flingToNext(direction: CGFloat) {
        guard !isTransitioning else { return }
        guard let upcoming = nextID ?? pickNext() else { return }
        isTransitioning = true
        Haptics.cardSwitch()
        switchDirection = direction < 0 ? 1 : -1

        let exitX = direction * (width + 180)
        withAnimation(AppMotion.resolve(.easeIn(duration: 0.22), reduceMotion: reduceMotion)) {
            dragOffset = CGSize(width: exitX, height: dragOffset.height * 0.4)
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: reduceMotion ? 60_000_000 : 210_000_000)
            if let currentID {
                history.append(currentID)
                recent.append(currentID)
            }
            if history.count > 50 { history.removeFirst(history.count - 50) }
            dragAxis = .none
            dragOffset = .zero
            switchSequence += 1
            currentID = upcoming
            nextID = nil
            prepareNext()
            isTransitioning = false
        }
    }

    private func goPrev() {
        guard let prev = history.popLast() else {
            Haptics.edgeBounce()
            withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                dragOffset = .zero
                dragAxis = .none
            }
            return
        }
        if let currentID { recent.append(currentID) }
        Haptics.cardSwitch()
        switchDirection = -1
        dragAxis = .none
        dragOffset = CGSize(width: -width * 0.85, height: 0)
        nextID = currentID
        switchSequence += 1
        currentID = prev
        withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
            dragOffset = .zero
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !isTransitioning else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                if dragAxis == .none && hypot(dx, dy) > 8 {
                    dragAxis = abs(dx) >= abs(dy) ? .horizontal : .down
                }
                if dragAxis == .horizontal {
                    dragOffset = CGSize(width: dx, height: dy * 0.35)
                } else {
                    dragOffset = CGSize(width: dx * 0.2, height: max(0, dy))
                }
            }
            .onEnded { value in
                guard !isTransitioning else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                let predictedX = value.predictedEndTranslation.width
                let predictedY = value.predictedEndTranslation.height

                if dragAxis == .horizontal && (abs(dx) > 85 || abs(predictedX) > 220) {
                    if dx < 0 {
                        flingToNext(direction: -1)
                    } else if history.isEmpty {
                        // Swipe right with empty history still gives another fresh random card like a deck.
                        flingToNext(direction: 1)
                    } else {
                        goPrev()
                    }
                    return
                }
                if dragAxis == .down && (dy > 95 || predictedY > 240) {
                    Haptics.impact(.light, intensity: 0.55)
                    dismiss()
                    return
                }
                withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                    dragOffset = .zero
                    dragAxis = .none
                }
            }
    }

    private func share(catalog: Catalog, card: Card) {
        Task { @MainActor in
            let text = CardActions.shareText(for: card, catalog: catalog)
            if let image = await CardActions.shareImage(for: card) {
                sharePayload = SharePayload(items: [image, text])
            } else {
                sharePayload = SharePayload(items: [text])
            }
        }
    }
}
