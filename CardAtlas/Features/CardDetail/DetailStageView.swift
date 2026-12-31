import SwiftUI

enum DetailMode: Hashable {
    case show
    case wallet
}

/// Unified hero stage for the detail screen: `展示` and `钱包` share the exact same
/// card node so mode switches morph smoothly without flashing or layout feedback loops.
struct DetailStageView: View {
    let card: Card
    let catalog: Catalog
    let neighbors: [Card]
    @Binding var mode: DetailMode
    @Binding var showClean: Bool
    let effect: CardEffect
    let stageNamespace: Namespace.ID
    let onSelectEffect: (CardEffect) -> Void
    let onOpenOriginal: () -> Void
    let onOpenImmersive: () -> Void
    var debugTilt: CGSize? = nil
    var switchDirection: Int = 1
    var switchSequence: Int = 0
    var selectedAsset: CardImageAsset? = nil
    var isActive: Bool = true

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("tiltEnabled") private var tiltEnabled = true
    @AppStorage("hasSeenEffectHint") private var hasSeenEffectHint = false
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

    @State private var width: CGFloat = 393
    @State private var dragTilt: CGSize = .zero
    @State private var sweepTilt: CGSize = .zero
    @State private var isDragging = false
    @State private var motion = MotionTilt()
    @State private var stackFull = false
    @State private var walletPhase: WalletPhase = .idle
    @State private var walletSheenTrigger: Int = 0
    @State private var simulateTask: Task<Void, Never>?
    @State private var sweepTask: Task<Void, Never>?

    enum WalletPhase {
        case idle, approaching, done
    }

    private var cardWidth: CGFloat { max(140, width - Theme.editorialMargin * 2) }
    private var cardHeight: CGFloat { cardWidth / CardAspect.ratio }
    private var cornerRadius: CGFloat { CardAspect.detailCorner(for: cardWidth) }
    private var isDarkCard: Bool { AmbientTint.isDarkCard(card.dominantColorHex) }

    private var tilt: CGSize {
        if let debugTilt { return debugTilt }
        if isDragging { return dragTilt }
        if hypot(sweepTilt.width, sweepTilt.height) > 0.005 { return sweepTilt }
        return tiltEnabled && !reduceMotion ? motion.tilt : .zero
    }

    private var shouldRunMotion: Bool {
        isActive && tiltEnabled && !reduceMotion && scenePhase == .active
    }

    private func updateMotionState() {
        if shouldRunMotion {
            motion.start()
        } else {
            motion.stop()
        }
    }

    private var strength: CGFloat { smoothstep(0.06, 1.0, hypot(tilt.width, tilt.height)) }

    var body: some View {
        VStack(spacing: 10) {
            unifiedStage
            controls
            hint
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
            guard newWidth.isFinite else { return }
            let clamped = min(max(200, newWidth), 1600)
            if abs(clamped - width) > 2 {
                width = clamped
            }
        }
        .onAppear {
            updateMotionState()
        }
        .onDisappear {
            motion.stop()
            simulateTask?.cancel()
            sweepTask?.cancel()
        }
        .onChange(of: reduceMotion) { _, reduce in
            if reduce { sweepTilt = .zero }
            updateMotionState()
        }
        .onChange(of: tiltEnabled) { _, _ in
            updateMotionState()
        }
        .onChange(of: isActive) { _, _ in
            updateMotionState()
        }
        .onChange(of: scenePhase) { _, _ in
            updateMotionState()
        }
        .onChange(of: tiltConfig, initial: true) { _, newConfig in
            motion.config = newConfig
        }
        .onChange(of: mode) { _, new in
            dragTilt = .zero
            isDragging = false
            walletPhase = .idle
            simulateTask?.cancel()
            if new != .wallet { stackFull = false }
        }
        .onChange(of: switchSequence) { _, _ in
            dragTilt = .zero
            sweepTilt = .zero
            walletPhase = .idle
            simulateTask?.cancel()
            playCardSwitchSweep(direction: switchDirection)
        }
        .onChange(of: card.id) { _, _ in
            dragTilt = .zero
            walletPhase = .idle
            simulateTask?.cancel()
        }
    }

    // MARK: Unified morphing stage

    private var unifiedStage: some View {
        let isWallet = mode == .wallet
        let topPad: CGFloat = {
            guard isWallet else { return 14 }
            if stackFull && !neighbors.isEmpty {
                return cardHeight * 0.43 * CGFloat(min(neighbors.count, 2)) + 26
            }
            return neighbors.isEmpty ? 26 : CGFloat(min(neighbors.count, 2)) * 26 + 20
        }()

        return VStack(spacing: isWallet ? 14 : 0) {
            ZStack {
                if !neighbors.isEmpty {
                    backCard(neighbors[0], level: 1, visible: isWallet)
                }
                if neighbors.count > 1 {
                    backCard(neighbors[1], level: 2, visible: isWallet)
                }

                cardSurface(
                    width: cardWidth,
                    corner: cornerRadius,
                    isWallet: isWallet,
                    maxTiltX: isWallet ? tiltConfig.maxTiltX + 1.0 : tiltConfig.maxTiltX,
                    maxTiltY: isWallet ? tiltConfig.maxTiltY + 1.0 : tiltConfig.maxTiltY
                )
                    .id(card.id)
                    .zoomTransitionSource(id: "stage-\(card.id)", in: stageNamespace)
                    .transition(.cardSwitch(direction: switchDirection, reduceMotion: reduceMotion, travel: cardWidth * 0.28))
                    .offset(y: isWallet && walletPhase == .approaching ? -14 : 0)
                    .scaleEffect(isWallet && walletPhase == .approaching ? 1.032 : 1)
                    .rotation3DEffect(.degrees(isWallet && walletPhase == .approaching ? 4.5 : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.35)
                    .gesture(stageDragGesture)
                    .onTapGesture {
                        hasSeenEffectHint = true
                        if isWallet {
                            simulateWalletTap()
                        } else {
                            Haptics.impact(.soft, intensity: 0.6)
                            onOpenImmersive()
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        isWallet
                            ? String(format: String(localized: "stage.a11y.wallet_format"), locale: .current, catalog.displayTitle(for: card))
                            : String(format: String(localized: "stage.a11y.show_format"), locale: .current, catalog.displayTitle(for: card))
                    )
                    .accessibilityHint(isWallet ? "stage.a11y.wallet_hint" : "stage.a11y.show_hint")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier(isWallet ? "walletCard" : "detailStageCard")
            }
            .padding(.top, topPad)
            .padding(.bottom, isWallet ? 2 : 18)
            .frame(maxWidth: .infinity)
            .background {
                // Keep bloom in .background so it never feeds into container width measurement.
                ZStack {
                    CardSwitchHaloOverlay(
                        trigger: switchSequence,
                        color: AmbientTint.color(for: card.dominantColorHex),
                        isDarkStage: false
                    )
                    if isWallet {
                        CardSwitchHaloOverlay(
                            trigger: walletPhase == .done ? walletSheenTrigger : 0,
                            color: Theme.accent,
                            isDarkStage: false
                        )
                    }
                }
                .frame(width: cardWidth * 1.25, height: cardHeight * 1.45)
                .clipped()
            }

            if isWallet {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        HStack(spacing: 9) {
                            WalletTapIndicator(phase: walletPhase, reduceMotion: reduceMotion)
                            Text(walletCaption)
                                .font(.footnote.weight(walletPhase == .idle ? .medium : .semibold))
                                .foregroundStyle(walletPhase == .done ? Theme.accent : (walletPhase == .approaching ? Theme.textPrimary : Theme.textSecondary))
                                .contentTransition(.opacity)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Picker("stage.wallet.stack_mode", selection: $stackFull.animation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion))) {
                            Text("stage.wallet.stack_compact").tag(false)
                            Text("stage.wallet.stack_full").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 128)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, Theme.editorialMargin)

                    Text("stage.wallet.disclaimer")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .padding(.bottom, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            stageBackground
                .padding(.top, -160)
                .allowsHitTesting(false)
        }
        .animation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion), value: walletPhase)
        .onChange(of: stackFull) { _, _ in Haptics.selection() }
    }

    private var stageBackground: some View {
        let isDark = colorScheme == .dark
        let tint = AmbientTint.pastelColor(for: card.dominantColorHex, isDark: isDark)
        return ZStack {
            if mode == .show {
                LinearGradient(
                    stops: [
                        .init(color: Theme.bgBase, location: 0.0),
                        .init(color: Theme.bgStage.opacity(isDark ? 0.55 : 0.42), location: 0.52),
                        .init(color: Theme.bgBase, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                LinearGradient(
                    stops: [
                        .init(color: Theme.walletBackground, location: 0.0),
                        .init(color: Theme.walletBackground, location: 0.78),
                        .init(color: Theme.bgBase, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            RadialGradient(
                colors: [
                    tint.opacity(mode == .show ? (isDark ? 0.34 : 0.28) : (isDark ? 0.22 : 0.16)),
                    tint.opacity(mode == .show ? (isDark ? 0.13 : 0.10) : (isDark ? 0.08 : 0.05)),
                    .clear,
                ],
                center: UnitPoint(x: 0.5, y: mode == .show ? 0.56 : 0.54),
                startRadius: 16,
                endRadius: max(cardWidth * 0.92, 300)
            )
            .animation(AppMotion.resolve(AppMotion.ambient, reduceMotion: reduceMotion), value: card.id)
        }
    }

    private var walletCaption: String {
        switch walletPhase {
        case .idle: String(localized: "stage.wallet.idle")
        case .approaching: String(localized: "stage.wallet.approaching")
        case .done: String(localized: "stage.wallet.done")
        }
    }

    private func backCard(_ card: Card, level: Int, visible: Bool) -> some View {
        let variant = CardAspect.variant(forPixelWidth: cardWidth * displayScale)
        let peekOffset: CGFloat = stackFull
            ? -(cardHeight * 0.43 * CGFloat(level))
            : -(CGFloat(level) * 26)
        let restingScale: CGFloat = stackFull
            ? (level == 1 ? 0.99 : 0.98)
            : (level == 1 ? 0.955 : 0.91)
        let targetOffset = visible ? (walletPhase == .approaching ? peekOffset * 0.65 : peekOffset) : 0
        let targetOpacity: Double = !visible ? 0 : (walletPhase == .approaching ? (level == 1 ? 0.42 : 0.25) : (stackFull ? 1.0 : 0.94))
        let parallaxFactor: CGFloat = visible ? (level == 1 ? 0.35 : 0.18) : 0
        let backTilt = CGSize(width: tilt.width * parallaxFactor, height: tilt.height * parallaxFactor)

        return RemoteCardImage(card: card, variant: variant, cornerRadius: cornerRadius, showsRing: false)
            .overlay {
                CardSpecularRim(cornerRadius: cornerRadius, isDark: colorScheme == .dark, lineWidth: 0.55)
            }
            .frame(width: cardWidth)
            .scaleEffect(visible ? (walletPhase == .approaching ? restingScale * 0.97 : restingScale) : 0.92)
            .rotation3DEffect(.degrees(Double(backTilt.height) * (tiltConfig.maxTiltX + 1.0)), axis: (x: 1, y: 0, z: 0), perspective: 0.46)
            .rotation3DEffect(.degrees(Double(-backTilt.width) * (tiltConfig.maxTiltY + 1.0)), axis: (x: 0, y: 1, z: 0), perspective: 0.46)
            .offset(x: backTilt.width * 5, y: targetOffset + backTilt.height * 4)
            .opacity(targetOpacity)
            .shadow(color: .black.opacity(0.14), radius: 12, x: -backTilt.width * 5, y: 6 - backTilt.height * 3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: Card surface (constant cornerRadius, borderless)

    private func cardSurface(width: CGFloat, corner: CGFloat, isWallet: Bool, maxTiltX: Double, maxTiltY: Double) -> some View {
        let clean = showClean && card.hasClean
        let variant: ImageVariant = clean ? .w1536 : CardAspect.variant(forPixelWidth: width * displayScale)
        let isDark = colorScheme == .dark
        let tint = AmbientTint.pastelColor(for: card.dominantColorHex, isDark: isDark)
        return RemoteCardImage(card: card, variant: variant, asset: selectedAsset, clean: clean, cornerRadius: corner, showsRing: false, keepPreviousWhileChanging: true)
            .saturation(effect == .metal ? 1 - 0.04 * strength : 1)
            .contrast(effect == .metal ? 1 + 0.03 * strength : 1)
            .overlay {
                CardEffectsOverlay(effect: effect, tilt: tilt, isDarkCard: isDarkCard, cornerRadius: corner)
            }
            .overlay {
                CardSpecularRim(cornerRadius: corner, isDark: isDark, lineWidth: 0.8)
            }
            .overlay {
                CardSwitchSheenOverlay(
                    trigger: switchSequence,
                    direction: switchDirection,
                    effect: effect,
                    isDarkCard: isDarkCard,
                    cornerRadius: corner,
                    fireOnAppear: true
                )
            }
            .overlay {
                if isWallet {
                    WalletTapCardOverlay(
                        phase: walletPhase,
                        sheenTrigger: walletSheenTrigger,
                        effect: effect == .none ? .gloss : effect,
                        isDarkCard: isDarkCard,
                        cornerRadius: corner
                    )
                }
            }
            .compositingGroup()
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .shadow(
                color: .black.opacity(isDark ? 0.42 : (isDarkCard ? 0.14 : 0.10)),
                radius: 10, x: -tilt.width * 6, y: 5 - tilt.height * 3
            )
            .shadow(
                color: tint.opacity(isDark ? 0.36 : 0.26),
                radius: 28, x: -tilt.width * 12, y: 16 - tilt.height * 6
            )
            .rotation3DEffect(.degrees(Double(tilt.height) * maxTiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.46)
            .rotation3DEffect(.degrees(Double(-tilt.width) * maxTiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.46)
            .offset(x: tilt.width * 5, y: tilt.height * 4)
            .frame(width: width, height: width / CardAspect.ratio)
            .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    // MARK: Controls (native segmented Picker without nested conflicting animations)

    private var controls: some View {
        Group {
            if card.hasClean || dynamicTypeSize.isAccessibilitySize {
                twoRowControls
            } else {
                ViewThatFits(in: .horizontal) {
                    compactSingleRowControls
                    twoRowControls
                }
            }
        }
        .padding(.horizontal, Theme.editorialMargin)
        .onChange(of: mode) { _, _ in Haptics.selection() }
    }

    private var compactSingleRowControls: some View {
        HStack(spacing: 8) {
            modePicker
                .frame(width: 136)

            Spacer(minLength: 6)

            effectMenuButton(verbose: false)
            originalSizeButton
        }
    }

    private var twoRowControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                modePicker
                originalSizeButton
            }

            HStack(spacing: 10) {
                effectMenuButton(verbose: true)

                Spacer(minLength: 0)

                if card.hasClean {
                    HStack(spacing: 6) {
                        Text("stage.artwork.title")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        Picker("stage.artwork.picker", selection: $showClean) {
                            Text("stage.artwork.branded").tag(false)
                            Text("stage.artwork.clean").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 112)
                    }
                }
            }
        }
    }

    private var modePicker: some View {
        Picker("stage.view_picker", selection: $mode.animation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion))) {
            Text("stage.mode.show").tag(DetailMode.show)
            Text("stage.mode.wallet").tag(DetailMode.wallet)
        }
        .pickerStyle(.segmented)
    }

    private var originalSizeButton: some View {
        Button {
            Haptics.selection()
            onOpenOriginal()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption.weight(.semibold))
                Text("stage.original_size")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.5))
            .shadow(color: Theme.panelShadow, radius: 4, x: 0, y: 1)
        }
        .buttonStyle(ChipPressButtonStyle())
    }

    private func effectMenuButton(verbose: Bool) -> some View {
        Menu {
            Picker("stage.effect.title", selection: Binding(
                get: { effect },
                set: { item in
                    onSelectEffect(item)
                    Haptics.selection()
                    playEffectPreviewSweep(for: item)
                }
            )) {
                ForEach(CardEffect.menuOrder) { item in
                    Label(item.label, systemImage: item.symbol).tag(item)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: effect.symbol)
                    .font(.caption.weight(.semibold))
                Text(
                    verbatim: verbose
                        ? String(format: String(localized: "stage.effect.label_format"), locale: .current, effect.label)
                        : effect.label
                )
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .opacity(0.68)
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 11)
            .frame(height: 32)
            .background(Theme.accentSoft, in: Capsule())
        }
        .buttonStyle(ChipPressButtonStyle())
        .accessibilityLabel(String(format: String(localized: "stage.effect.label_format"), locale: .current, effect.label))
    }

    @ViewBuilder
    private var hint: some View {
        if !hasSeenEffectHint {
            Text(mode == .show ? "stage.hint.show" : "stage.hint.wallet")
                .font(.caption)
                .foregroundStyle(Theme.textTertiary)
                .transition(.opacity)
                .task {
                    try? await Task.sleep(nanoseconds: 3_500_000_000)
                    withAnimation(.easeOut(duration: 0.25)) {
                        hasSeenEffectHint = true
                    }
                }
        }
    }

    // MARK: Actions & Animations

    private func simulateWalletTap() {
        guard walletPhase == .idle else { return }
        simulateTask?.cancel()
        Haptics.impact(.medium)
        withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
            walletPhase = .approaching
            walletSheenTrigger += 1
        }
        simulateTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_050_000_000)
            guard !Task.isCancelled else { return }
            let settle = reduceMotion ? Animation.easeOut(duration: 0.14) : Animation.spring(duration: 0.50, bounce: 0.20)
            withAnimation(settle) {
                walletPhase = .done
                walletSheenTrigger += 1
            }
            Haptics.notify(.success)
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                walletPhase = .idle
            }
        }
    }

    /// One-shot 0.8s optical sweep when the user picks a new effect, settling cleanly back to original art.
    private func playEffectPreviewSweep(for newEffect: CardEffect) {
        sweepTask?.cancel()
        guard newEffect != .none, !reduceMotion else {
            sweepTilt = .zero
            return
        }
        sweepTask = Task { @MainActor in
            let steps = 36
            let totalDuration: Double = 0.78
            for i in 0...steps {
                guard !Task.isCancelled else { return }
                let p = Double(i) / Double(steps)
                let bell = sin(p * .pi)
                let tx = sin(p * .pi * 2 - .pi / 2) * 0.72 * bell
                let ty = sin(p * .pi) * 0.20
                sweepTilt = CGSize(width: tx, height: ty)
                try? await Task.sleep(nanoseconds: UInt64((totalDuration / Double(steps)) * 1_000_000_000))
            }
            withAnimation(AppMotion.smooth) { sweepTilt = .zero }
        }
    }

    /// Directional sheen tilt triggered as a new card swings into view.
    private func playCardSwitchSweep(direction: Int) {
        sweepTask?.cancel()
        guard effect != .none, !reduceMotion else {
            sweepTilt = .zero
            return
        }
        let dir: Double = direction >= 0 ? 1 : -1
        sweepTask = Task { @MainActor in
            let steps = 28
            let totalDuration: Double = 0.58
            for i in 0...steps {
                guard !Task.isCancelled else { return }
                let p = Double(i) / Double(steps)
                let bell = sin(p * .pi)
                let tx = (p * 2 - 1) * 0.78 * dir * bell
                let ty = 0.14 * bell
                sweepTilt = CGSize(width: tx, height: ty)
                try? await Task.sleep(nanoseconds: UInt64((totalDuration / Double(steps)) * 1_000_000_000))
            }
            withAnimation(AppMotion.smooth) { sweepTilt = .zero }
        }
    }

    // MARK: Gestures

    private var stageDragGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                isDragging = true
                sweepTask?.cancel()
                sweepTilt = .zero
                hasSeenEffectHint = true
                if !reduceMotion {
                    dragTilt = CGSize(
                        width: clampTilt(value.translation.width / (cardWidth * 0.45)),
                        height: clampTilt(value.translation.height / (cardHeight * 0.45))
                    )
                }
            }
            .onEnded { value in
                withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                    isDragging = false
                    dragTilt = .zero
                }
                if mode == .show, value.translation.height < -70, abs(value.translation.width) < 90 {
                    Haptics.impact(.soft, intensity: 0.6)
                    onOpenImmersive()
                }
            }
    }
}

/// Subtle contactless reader light + optical sheen on the card surface during simulated tap.
/// Keeps the artwork 100% unobstructed (never stamps badges or stickers across the card face).
private struct WalletTapCardOverlay: View {
    let phase: DetailStageView.WalletPhase
    let sheenTrigger: Int
    let effect: CardEffect
    let isDarkCard: Bool
    let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            CardSwitchSheenOverlay(
                trigger: sheenTrigger,
                direction: 1,
                effect: effect,
                isDarkCard: isDarkCard,
                cornerRadius: cornerRadius,
                fireOnAppear: false
            )

            // Whisper-soft reader glow kissing the top edge of the card while approaching.
            LinearGradient(
                colors: [
                    Theme.accent.opacity(phase == .approaching ? 0.34 : 0),
                    Theme.accent.opacity(phase == .approaching ? 0.08 : 0),
                    .clear,
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 52)
            .opacity(reduceMotion ? 0 : 1)
            .blendMode(isDarkCard ? .screen : .normal)
            .animation(.easeInOut(duration: 0.35), value: phase)

            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Theme.accent.opacity(phase == .approaching ? 0.65 : (phase == .done ? 0.42 : 0)),
                            Theme.accent.opacity(phase == .done ? 0.18 : 0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: phase == .idle ? 0 : 1.5
                )
                .animation(.easeOut(duration: 0.32), value: phase)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Apple Pay-inspired 30×30pt status indicator placed below the card:
/// idle contactless glyph -> smooth spinning arc ring -> morphs into a self-drawing checkmark.
private struct WalletTapIndicator: View {
    let phase: DetailStageView.WalletPhase
    let reduceMotion: Bool

    @State private var spinning = false
    @State private var checkProgress: CGFloat = 0
    @State private var ripple = false

    var body: some View {
        ZStack {
            // Single one-shot subtle ripple on completion (never repeatForever).
            Circle()
                .stroke(Theme.accent.opacity(ripple ? 0 : 0.45), lineWidth: 1.5)
                .frame(width: 28, height: 28)
                .scaleEffect(ripple ? 1.65 : 1.0)
                .opacity(phase == .done && !reduceMotion ? 1 : 0)

            switch phase {
            case .idle:
                Circle()
                    .fill(Theme.surfaceMuted)
                    .overlay(Circle().strokeBorder(Theme.separator, lineWidth: 0.5))
                Image(systemName: "wave.3.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))

            case .approaching:
                Circle()
                    .fill(Theme.accentSoft)
                Circle()
                    .trim(from: 0.08, to: 0.72)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .padding(1)
                    .rotationEffect(.degrees(spinning ? 360 : 0))
                    .animation(
                        reduceMotion
                            ? nil
                            : .linear(duration: 0.85).repeatForever(autoreverses: false),
                        value: spinning
                    )
                Image(systemName: "wave.3.right")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(Theme.accent)

            case .done:
                Circle()
                    .fill(Theme.accentFill)
                    .shadow(color: Theme.accent.opacity(0.28), radius: 6, x: 0, y: 2)
                CheckmarkStrokeShape()
                    .trim(from: 0, to: checkProgress)
                    .stroke(
                        Theme.onAccentFill,
                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                    )
                    .padding(7.5)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
        .onChange(of: phase, initial: true) { _, newPhase in
            switch newPhase {
            case .idle:
                spinning = false
                checkProgress = 0
                ripple = false
            case .approaching:
                checkProgress = 0
                ripple = false
                spinning = false
                if !reduceMotion {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 16_000_000)
                        if phase == .approaching { spinning = true }
                    }
                }
            case .done:
                spinning = false
                if reduceMotion {
                    checkProgress = 1
                    ripple = false
                } else {
                    checkProgress = 0
                    ripple = false
                    withAnimation(.easeOut(duration: 0.30).delay(0.06)) {
                        checkProgress = 1
                    }
                    withAnimation(.easeOut(duration: 0.58)) {
                        ripple = true
                    }
                }
            }
        }
    }
}

private struct CheckmarkStrokeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.minY + rect.height * 0.52))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.40, y: rect.minY + rect.height * 0.80))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.88, y: rect.minY + rect.height * 0.24))
        return path
    }
}
