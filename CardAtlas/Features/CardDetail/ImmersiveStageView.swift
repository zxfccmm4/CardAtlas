import SwiftUI

/// Full-screen dark stage with axis-locked interactive gestures:
/// - Horizontal drag slides the centered card track 1:1 while cross-fading the stationary ambient backdrop.
/// - Downward drag scales down and fades the backdrop to dismiss interactively.
/// - Small/upward drags tilt the card to drive optical light effects.
struct ImmersiveStageView: View {
    let catalog: Catalog
    let siblings: [String]
    let clean: Bool
    let initialEffect: CardEffect

    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("tiltEnabled") private var tiltEnabled = true
    @AppStorage(MotionTiltConfig.Keys.horizontalAngle) private var tiltHorizontalAngle = MotionTiltConfig.default.horizontalAngle
    @AppStorage(MotionTiltConfig.Keys.verticalAngle) private var tiltVerticalAngle = MotionTiltConfig.default.verticalAngle
    @AppStorage(MotionTiltConfig.Keys.timeConstantMs) private var tiltTimeConstantMs = MotionTiltConfig.default.timeConstantMs
    @AppStorage(MotionTiltConfig.Keys.maxTiltY) private var tiltMaxAngleY = MotionTiltConfig.default.maxTiltY
    @AppStorage(MotionTiltConfig.Keys.maxTiltX) private var tiltMaxAngleX = MotionTiltConfig.default.maxTiltX

    private var tiltConfig: MotionTiltConfig {
        MotionTiltConfig(
            horizontalAngle: tiltHorizontalAngle,
            verticalAngle: tiltVerticalAngle,
            timeConstantMs: tiltTimeConstantMs,
            maxTiltY: tiltMaxAngleY,
            maxTiltX: tiltMaxAngleX
        ).clamped
    }

    @State private var anchorID: String
    @State private var displayedID: String
    @State private var effect: CardEffect
    @State private var tilt: CGSize = .zero
    @State private var swipeX: CGFloat = 0
    @State private var dismissOffset: CGSize = .zero
    @State private var dragAxis: DragAxis = .none
    @State private var activeSwitchTarget: String?
    @State private var switchGeneration: Int = 0
    @State private var motion = MotionTilt()
    @State private var showControls = true
    @State private var switchDirection: Int = 1
    @State private var switchSequence: Int = 0
    @State private var sweepTilt: CGSize = .zero
    @State private var sweepTask: Task<Void, Never>?

    enum DragAxis { case none, horizontal, down, tilt }

    private struct CardSlot: Identifiable {
        let card: Card
        let relativeIndex: Int
        var id: String { card.id }
    }

    init(catalog: Catalog, startCard: Card, siblings: [String], effect: CardEffect, clean: Bool) {
        self.catalog = catalog
        self.siblings = siblings.isEmpty ? [startCard.id] : siblings
        self.clean = clean
        self.initialEffect = effect
        self._anchorID = State(initialValue: startCard.id)
        self._displayedID = State(initialValue: startCard.id)
        self._effect = State(initialValue: effect)
    }

    private var anchorCard: Card {
        catalog.card(anchorID) ?? catalog.cards[0]
    }

    private var displayedCard: Card {
        catalog.card(displayedID) ?? anchorCard
    }

    private var immersiveMeta: String {
        [
            catalog.issuerDisplayName(for: displayedCard),
            catalog.typeName(displayedCard.type),
            catalog.networkName(displayedCard.networkIndex),
            catalog.regionName(displayedCard.regionCode),
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
    }

    private var immersiveBadges: [(text: String, highlighted: Bool)] {
        var items: [(String, Bool)] = []
        if displayedCard.featured {
            items.append((String(localized: "badge.featured"), true))
        }
        if let origin = displayedCard.origin {
            items.append((origin.label, origin == .original))
        }
        if displayedCard.hasClean {
            items.append((String(localized: "badge.has_clean"), false))
        }
        if displayedCard.hasLayers {
            items.append((String(localized: "badge.layers"), false))
        }
        for idx in displayedCard.themeIndices.prefix(3) {
            if let name = catalog.themeName(idx) {
                items.append((name, false))
            }
        }
        return items
    }

    private var anchorIndex: Int? { siblings.firstIndex(of: anchorID) }
    private var displayedIndex: Int? { siblings.firstIndex(of: displayedID) }
    private var prevID: String? { anchorIndex.flatMap { $0 > 0 ? siblings[$0 - 1] : nil } }
    private var nextID: String? { anchorIndex.flatMap { $0 + 1 < siblings.count ? siblings[$0 + 1] : nil } }
    private var prevCard: Card? { prevID.flatMap { catalog.card($0) } }
    private var nextCard: Card? { nextID.flatMap { catalog.card($0) } }

    private func effectiveTilt(for slotCard: Card) -> CGSize {
        let isAnchor = slotCard.id == anchorID
        let isDisplayed = slotCard.id == displayedID
        if dragAxis == .tilt && isAnchor { return tilt }
        if isDisplayed && hypot(sweepTilt.width, sweepTilt.height) > 0.005 { return sweepTilt }
        if tiltEnabled && !reduceMotion && dragAxis == .none && activeSwitchTarget == nil && isAnchor {
            return motion.tilt
        }
        return .zero
    }

    private var dismissProgress: CGFloat {
        guard dragAxis == .down else { return 0 }
        return min(max(dismissOffset.height / 240, 0), 1)
    }

    private var cardSlots: [CardSlot] {
        if reduceMotion || dragAxis == .down {
            return [CardSlot(card: anchorCard, relativeIndex: 0)]
        }
        var slots: [CardSlot] = []
        if let prevCard, prevCard.id != anchorCard.id {
            slots.append(CardSlot(card: prevCard, relativeIndex: -1))
        }
        slots.append(CardSlot(card: anchorCard, relativeIndex: 0))
        if let nextCard, nextCard.id != anchorCard.id, nextCard.id != prevCard?.id {
            slots.append(CardSlot(card: nextCard, relativeIndex: 1))
        }
        return slots
    }

    var body: some View {
        GeometryReader { geo in
            let pageWidth = max(geo.size.width, 1)
            let cardWidth = max(160, pageWidth * 0.92)
            let cardHeight = cardWidth / CardAspect.ratio
            let radius = CardAspect.detailCorner(for: cardWidth)

            ZStack {
                Theme.immersiveBackground
                    .opacity(1 - dismissProgress * 0.65)
                    .ignoresSafeArea()

                ambientBackdrop(size: geo.size, pageStride: pageWidth)

                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                            showControls.toggle()
                        }
                    }
                    .gesture(dragGesture(pageStride: pageWidth, cardWidth: cardWidth, cardHeight: cardHeight))

                ZStack {
                    ForEach(cardSlots) { slot in
                        cardSlotView(
                            card: slot.card,
                            width: cardWidth,
                            radius: radius
                        )
                        .offset(x: CGFloat(slot.relativeIndex) * pageWidth)
                    }
                }
                .offset(x: reduceMotion ? 0 : swipeX)
                .frame(width: geo.size.width, height: geo.size.height)
                .allowsHitTesting(false)

                if showControls {
                    controlsOverlay
                        .opacity(1 - dismissProgress * 1.4)
                        .transition(.opacity)
                }
            }
        }
        .background(Theme.immersiveBackground.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .statusBarHidden(true)
        .onAppear {
            updateMotionState()
            prefetchNeighbors()
        }
        .onDisappear {
            motion.stop()
            sweepTask?.cancel()
        }
        .onChange(of: reduceMotion) { _, reduce in
            if reduce { sweepTilt = .zero }
            updateMotionState()
        }
        .onChange(of: tiltEnabled) { _, _ in
            updateMotionState()
        }
        .onChange(of: scenePhase) { _, _ in
            updateMotionState()
        }
        .onChange(of: tiltConfig, initial: true) { _, newConfig in
            motion.config = newConfig
        }
        .onChange(of: anchorID) { _, _ in prefetchNeighbors() }
    }

    private func updateMotionState() {
        if tiltEnabled && !reduceMotion && scenePhase == .active {
            motion.start()
        } else {
            motion.stop()
        }
    }

    // MARK: Stationary ambient backdrop (cross-fades by opacity only)

    private func ambientBackdrop(size: CGSize, pageStride: CGFloat) -> some View {
        let maxRadius = max(480, hypot(size.width, size.height) * 0.56)
        let rawProgress = reduceMotion ? 0 : (swipeX / max(pageStride, 1))
        let progressToNext = min(max(-rawProgress, 0), 1)
        let progressToPrev = min(max(rawProgress, 0), 1)

        let nextSameTint = nextCard.map { sameTintHex($0.dominantColorHex, anchorCard.dominantColorHex) } ?? true
        let prevSameTint = prevCard.map { sameTintHex($0.dominantColorHex, anchorCard.dominantColorHex) } ?? true

        let targetNextAlpha: Double = (nextCard != nil && !nextSameTint) ? Double(progressToNext) : 0
        let targetPrevAlpha: Double = (prevCard != nil && !prevSameTint) ? Double(progressToPrev) : 0
        let anchorAlpha: Double = 1.0 - max(targetNextAlpha, targetPrevAlpha)

        return ZStack {
            ambientGradient(for: anchorCard.dominantColorHex, maxRadius: maxRadius)
                .id(anchorCard.id)
                .transition(.opacity)
                .opacity(anchorAlpha)
            if !reduceMotion, let nextCard, !nextSameTint {
                ambientGradient(for: nextCard.dominantColorHex, maxRadius: maxRadius)
                    .opacity(targetNextAlpha)
            }
            if !reduceMotion, let prevCard, !prevSameTint {
                ambientGradient(for: prevCard.dominantColorHex, maxRadius: maxRadius)
                    .opacity(targetPrevAlpha)
            }
        }
        .opacity(1 - dismissProgress * 0.9)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func sameTintHex(_ lhs: String?, _ rhs: String?) -> Bool {
        lhs?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            == rhs?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func ambientGradient(for hex: String?, maxRadius: CGFloat) -> some View {
        RadialGradient(
            colors: [AmbientTint.color(for: hex).opacity(0.36), .clear],
            center: .center,
            startRadius: 20,
            endRadius: maxRadius
        )
    }

    // MARK: Card slot

    private func cardSlotView(card: Card, width cardWidth: CGFloat, radius: CGFloat) -> some View {
        let variant = CardAspect.variant(forPixelWidth: cardWidth * displayScale)
        let isAnchor = card.id == anchorID
        let isDisplayed = card.id == displayedID
        let isDarkCard = AmbientTint.isDarkCard(card.dominantColorHex)
        let cardTilt = effectiveTilt(for: card)
        let strength = smoothstep(0.06, 1.0, hypot(cardTilt.width, cardTilt.height))
        let downScale = isAnchor ? (1 - dismissProgress * 0.16) : 1
        let itemDismissOffset = isAnchor ? dismissOffset : .zero

        let cardHeight = cardWidth / CardAspect.ratio
        return RemoteCardImage(card: card, variant: variant, clean: clean && card.hasClean, cornerRadius: radius, showsRing: false)
            .saturation(effect == .metal ? 1 - 0.06 * strength : 1)
            .contrast(effect == .metal ? 1 + 0.04 * strength : 1)
            .overlay {
                CardEffectsOverlay(effect: effect, tilt: cardTilt, isDarkCard: isDarkCard, cornerRadius: radius)
            }
            .overlay {
                if isDisplayed {
                    CardSwitchSheenOverlay(
                        trigger: switchSequence,
                        direction: switchDirection,
                        effect: effect,
                        isDarkCard: isDarkCard,
                        cornerRadius: radius,
                        fireOnAppear: true
                    )
                }
            }
            .compositingGroup()
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .rotation3DEffect(.degrees(Double(cardTilt.height) * tiltConfig.maxTiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.46)
            .rotation3DEffect(.degrees(Double(-cardTilt.width) * tiltConfig.maxTiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.46)
            .scaleEffect(downScale)
            .offset(x: itemDismissOffset.width + cardTilt.width * 5, y: itemDismissOffset.height + cardTilt.height * 4)
            .frame(width: cardWidth, height: cardHeight)
        .transition(.opacity)
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(!isDisplayed)
        .accessibilityLabel(String(format: String(localized: "immersive.a11y_label_format"), locale: .current, catalog.displayTitle(for: card)))
        .accessibilityHint("immersive.a11y_hint")
    }

    private var controlsOverlay: some View {
        VStack {
            HStack(spacing: 10) {
                Button {
                    Haptics.impact(.light, intensity: 0.55)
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

                if let i = displayedIndex, siblings.count > 1 {
                    Text("\(i + 1) / \(siblings.count)")
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .appDarkGlassSurface(in: Capsule())
                        .contentTransition(.numericText())
                }

                Spacer()

                Menu {
                    ForEach(CardEffect.menuOrder) { item in
                        Button {
                            effect = item
                            Haptics.selection()
                            playEffectSweep(direction: 1, duration: 0.72)
                        } label: {
                            if item == effect {
                                Label(item.label, systemImage: "checkmark")
                            } else {
                                Label(item.label, systemImage: item.symbol)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: effect.symbol)
                            .font(.caption)
                        Text(effect.label)
                            .font(.footnote.weight(.medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .appDarkGlassSurface(in: Capsule())
                }
                .accessibilityLabel(String(format: String(localized: "stage.effect.label_format"), locale: .current, effect.label))
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(catalog.displayTitle(for: displayedCard))
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if let alt = catalog.alternateTitle(for: displayedCard) {
                            Text(alt)
                                .font(.subheadline)
                                .foregroundStyle(Theme.darkChromeMuted)
                                .lineLimit(1)
                        }
                    }

                    if let author = catalog.author(for: displayedCard) {
                        HStack(spacing: 7) {
                            AvatarView(path: author.image, name: author.name, size: 22)
                            Text(author.name)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                            if !author.handle.isEmpty {
                                Text("@\(author.handle)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.darkChromeHint)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            if displayedCard.publishedAt.timeIntervalSince1970 > 0 {
                                Text(Formatters.date(displayedCard.publishedAt))
                                    .font(.caption)
                                    .foregroundStyle(Theme.darkChromeHint)
                                    .monospacedDigit()
                            }
                        }
                    } else if displayedCard.publishedAt.timeIntervalSince1970 > 0 {
                        Text(Formatters.date(displayedCard.publishedAt))
                            .font(.caption)
                            .foregroundStyle(Theme.darkChromeHint)
                            .monospacedDigit()
                    }

                    if !immersiveMeta.isEmpty {
                        Text(immersiveMeta)
                            .font(.footnote)
                            .foregroundStyle(Theme.darkChromeMuted)
                            .lineLimit(2)
                    }

                    let badges = immersiveBadges
                    if !badges.isEmpty {
                        FlowLayout(spacing: 6, lineSpacing: 5) {
                            ForEach(Array(badges.enumerated()), id: \.offset) { _, badge in
                                Text(badge.text)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(badge.highlighted ? Theme.accent : .white.opacity(0.84))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        badge.highlighted ? Theme.accent.opacity(0.20) : Color.white.opacity(0.10),
                                        in: Capsule()
                                    )
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        if displayedCard.likeCount > 0 {
                            Label(Formatters.compact(displayedCard.likeCount), systemImage: "heart")
                                .monospacedDigit()
                        }
                        if displayedCard.downloadCount > 0 {
                            Label(Formatters.compact(displayedCard.downloadCount), systemImage: "arrow.down.circle")
                                .monospacedDigit()
                        }
                        if displayedCard.commentCount > 0 {
                            Label(Formatters.compact(displayedCard.commentCount), systemImage: "bubble.left")
                                .monospacedDigit()
                        }
                        Spacer(minLength: 4)
                        Text("1536 × 969")
                            .font(.caption2)
                            .foregroundStyle(Theme.darkChromeHint)
                            .monospacedDigit()
                    }
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
                    .foregroundStyle(Theme.darkChromeMuted)
                }
                .id(displayedCard.id)
                .transition(.opacity)
                Text(siblings.count > 1 ? "immersive.hint.multi" : "immersive.hint.single")
                    .font(.caption2)
                    .foregroundStyle(Theme.darkChromeHint)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    // MARK: Axis-locked gestures

    private func dragGesture(pageStride: CGFloat, cardWidth: CGFloat, cardHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                // If the user grabs mid-settle, commit the pending card so consecutive swipes never drop.
                if activeSwitchTarget != nil {
                    commitPendingSwitchIfNeeded()
                }
                let dx = value.translation.width
                let dy = value.translation.height
                if dragAxis == .none && hypot(dx, dy) > 10 {
                    if abs(dx) > abs(dy) * 1.15 && siblings.count > 1 {
                        dragAxis = .horizontal
                    } else if dy > 10 && dy > abs(dx) {
                        dragAxis = .down
                    } else {
                        dragAxis = .tilt
                    }
                }

                switch dragAxis {
                case .horizontal:
                    guard !reduceMotion else { return }
                    let atEdge = (dx > 0 && prevID == nil) || (dx < 0 && nextID == nil)
                    swipeX = atEdge ? dx * 0.25 : max(-pageStride, min(pageStride, dx))
                case .down:
                    dismissOffset = CGSize(width: dx * 0.18, height: max(0, dy))
                case .tilt, .none:
                    if !reduceMotion {
                        tilt = CGSize(
                            width: clampTilt(dx / (cardWidth * 0.35)),
                            height: clampTilt(dy / (cardHeight * 0.35))
                        )
                    }
                }
            }
            .onEnded { value in
                let axis = dragAxis
                let dx = value.translation.width
                let dy = value.translation.height
                let predictedX = value.predictedEndTranslation.width
                let predictedY = value.predictedEndTranslation.height

                dragAxis = .none

                withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                    tilt = .zero
                }

                if axis == .horizontal {
                    let distanceTrigger = abs(dx) > max(70, pageStride * 0.24) && dx * predictedX >= 0
                    let velocityTrigger = abs(predictedX) > max(190, pageStride * 0.55)
                    if distanceTrigger || velocityTrigger {
                        let goForward = velocityTrigger ? predictedX < 0 : dx < 0
                        startSwitch(direction: goForward ? 1 : -1, pageStride: pageStride)
                        return
                    }
                    withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                        swipeX = 0
                    }
                    return
                }
                if axis == .down, dy > 95 || predictedY > 240 {
                    Haptics.impact(.light, intensity: 0.55)
                    dismiss()
                    return
                }
                withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                    dismissOffset = .zero
                }
            }
    }

    private func startSwitch(direction: Int, pageStride: CGFloat) {
        guard let targetID = (direction > 0 ? nextID : prevID) else {
            Haptics.edgeBounce()
            withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                swipeX = 0
            }
            return
        }

        switchDirection = direction
        Haptics.cardSwitch()

        if reduceMotion {
            withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: true)) {
                anchorID = targetID
                displayedID = targetID
                swipeX = 0
            }
            return
        }

        switchGeneration += 1
        let gen = switchGeneration
        activeSwitchTarget = targetID

        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
            displayedID = targetID
            switchSequence += 1
        }
        playEffectSweep(direction: direction, duration: 0.54)

        withAnimation(.spring(duration: 0.34, bounce: 0.04), completionCriteria: .logicallyComplete) {
            swipeX = CGFloat(-direction) * pageStride
        } completion: {
            Task { @MainActor in
                guard switchGeneration == gen, activeSwitchTarget == targetID else { return }
                finalizeSwitch(to: targetID)
            }
        }
    }

    private func commitPendingSwitchIfNeeded() {
        guard let targetID = activeSwitchTarget else { return }
        switchGeneration += 1
        finalizeSwitch(to: targetID)
    }

    private func finalizeSwitch(to targetID: String) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            anchorID = targetID
            displayedID = targetID
            swipeX = 0
            activeSwitchTarget = nil
        }
    }

    private func playEffectSweep(direction: Int, duration: Double) {
        sweepTask?.cancel()
        guard effect != .none, !reduceMotion else {
            sweepTilt = .zero
            return
        }
        let dir: Double = direction >= 0 ? 1 : -1
        sweepTask = Task { @MainActor in
            let steps = 26
            for i in 0...steps {
                guard !Task.isCancelled else { return }
                let p = Double(i) / Double(steps)
                let bell = sin(p * .pi)
                let tx = (p * 2 - 1) * 0.78 * dir * bell
                let ty = 0.16 * bell
                sweepTilt = CGSize(width: tx, height: ty)
                try? await Task.sleep(nanoseconds: UInt64((duration / Double(steps)) * 1_000_000_000))
            }
            withAnimation(AppMotion.smooth) { sweepTilt = .zero }
        }
    }

    private func prefetchNeighbors() {
        var keys: [ImageKey] = []
        for id in [prevID, nextID].compactMap({ $0 }) {
            if let c = catalog.card(id) {
                keys.append(ImageKey(card: c, variant: .w1024))
            }
        }
        guard !keys.isEmpty else { return }
        Task { await ImagePipeline.shared.prefetch(keys) }
    }
}
