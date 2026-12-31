import SwiftUI

enum CardEffect: String, CaseIterable, Identifiable, Sendable {
    case none
    case gloss
    case holo
    case metal

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: String(localized: "effect.none")
        case .gloss: String(localized: "effect.gloss")
        case .holo: String(localized: "effect.holo")
        case .metal: String(localized: "effect.metal")
        }
    }

    var symbol: String {
        switch self {
        case .none: "slash.circle"
        case .gloss: "sparkles"
        case .holo: "rainbow"
        case .metal: "diamond.fill"
        }
    }

    /// Order shown in menus (无 / 光泽 / 幻彩 / 金属).
    static let menuOrder: [CardEffect] = [.none, .gloss, .holo, .metal]
}

func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
    let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
    return t * t * (3 - 2 * t)
}

func clampTilt(_ value: CGFloat) -> CGFloat {
    min(max(value, -1), 1)
}

/// Optical sheen overlay designed to feel like Apple Wallet cards:
/// - At rest (`tilt == .zero`), completely invisible so authored artwork stays untouched.
/// - All spectral/specular bands use multi-stop Gaussian-like horizontal and vertical fades
///   so edges never appear sharp or sticker-like.
/// - Adapts opacity & blend modes for light vs dark cards to avoid blowing out bright designs.
struct CardEffectsOverlay: View {
    let effect: CardEffect
    let tilt: CGSize
    var isDarkCard: Bool = true
    var cornerRadius: CGFloat = Theme.cardCornerDetail

    var body: some View {
        let magnitude = hypot(tilt.width, tilt.height)
        let strength = smoothstep(0.06, 1.0, magnitude)
        if effect == .none || strength < 0.004 {
            EmptyView()
        } else {
            GeometryReader { geo in
                ZStack {
                    switch effect {
                    case .gloss:
                        gloss(size: geo.size)
                    case .holo:
                        holo(size: geo.size)
                    case .metal:
                        metal(size: geo.size)
                    case .none:
                        Color.clear
                    }
                }
                .opacity(strength)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: Gloss — broad specular sheet + tracked hotspot

    private func gloss(size: CGSize) -> some View {
        let w = size.width
        let h = size.height
        let peak: Double = isDarkCard ? 0.24 : 0.16
        return ZStack {
            featheredBand(
                size: size,
                widthFraction: 0.84,
                stops: [
                    .init(color: .white.opacity(0), location: 0),
                    .init(color: .white.opacity(peak * 0.18), location: 0.20),
                    .init(color: .white.opacity(peak), location: 0.50),
                    .init(color: .white.opacity(peak * 0.18), location: 0.80),
                    .init(color: .white.opacity(0), location: 1),
                ],
                angle: 24 + Double(tilt.width) * 5,
                offset: CGSize(width: tilt.width * w * 0.30, height: tilt.height * h * 0.12)
            )
            .blendMode(.screen)

            RadialGradient(
                colors: [
                    .white.opacity(isDarkCard ? 0.26 : 0.18),
                    .white.opacity(isDarkCard ? 0.06 : 0.04),
                    .clear,
                ],
                center: UnitPoint(x: 0.5 + tilt.width * 0.32, y: 0.5 + tilt.height * 0.32),
                startRadius: 0,
                endRadius: max(w, h) * 0.68
            )
            .blendMode(.screen)
        }
    }

    // MARK: Holo — dual-layer feathered interference spectrum (zero hard edges)

    private func holo(size: CGSize) -> some View {
        let w = size.width
        let h = size.height
        let wideStops: [Gradient.Stop] = [
            .init(color: Color(hex: "#FFBFE1").opacity(0), location: 0.0),
            .init(color: Color(hex: "#FFBFE1").opacity(0.18), location: 0.18),
            .init(color: Color(hex: "#FFECB8").opacity(0.42), location: 0.36),
            .init(color: Color(hex: "#B0F4DA").opacity(0.48), location: 0.50),
            .init(color: Color(hex: "#AEDBFF").opacity(0.42), location: 0.64),
            .init(color: Color(hex: "#D4BCFF").opacity(0.18), location: 0.82),
            .init(color: Color(hex: "#D4BCFF").opacity(0), location: 1.0),
        ]
        let coreStops: [Gradient.Stop] = [
            .init(color: Color(hex: "#FFACDC").opacity(0), location: 0.0),
            .init(color: Color(hex: "#FFD6A0").opacity(0.14), location: 0.24),
            .init(color: Color(hex: "#94F5DE").opacity(0.52), location: 0.45),
            .init(color: Color(hex: "#9BCCFF").opacity(0.56), location: 0.55),
            .init(color: Color(hex: "#DEAFFF").opacity(0.20), location: 0.74),
            .init(color: Color(hex: "#DEAFFF").opacity(0), location: 1.0),
        ]
        let hueA = Double(tilt.width) * 32
        let hueB = Double(-tilt.width) * 40
        return ZStack {
            featheredBand(
                size: size,
                widthFraction: 1.25,
                stops: wideStops,
                angle: 22 - Double(tilt.width) * 4,
                offset: CGSize(width: tilt.width * w * 0.22, height: tilt.height * h * 0.08)
            )
            .hueRotation(.degrees(hueA))
            .opacity(isDarkCard ? 0.48 : 0.36)
            .blendMode(isDarkCard ? .screen : .softLight)

            featheredBand(
                size: size,
                widthFraction: 0.68,
                stops: coreStops,
                angle: 27 + Double(tilt.width) * 6,
                offset: CGSize(width: tilt.width * w * 0.26, height: tilt.height * h * 0.12)
            )
            .hueRotation(.degrees(hueB))
            .opacity(isDarkCard ? 0.52 : 0.30)
            .blendMode(isDarkCard ? .screen : .overlay)
        }
    }

    // MARK: Metal — fine anisotropic brushed grain + crossed specular beams

    private func metal(size: CGSize) -> some View {
        let w = size.width
        let peakWide: Double = isDarkCard ? 0.16 : 0.10
        let peakSharp: Double = isDarkCard ? 0.34 : 0.22
        return ZStack {
            BrushedMetalGrain()
                .opacity(isDarkCard ? 0.72 : 0.48)

            featheredBand(
                size: size,
                widthFraction: 0.64,
                stops: [
                    .init(color: .white.opacity(0), location: 0),
                    .init(color: .white.opacity(peakWide * 0.25), location: 0.24),
                    .init(color: .white.opacity(peakWide), location: 0.50),
                    .init(color: .white.opacity(peakWide * 0.25), location: 0.76),
                    .init(color: .white.opacity(0), location: 1),
                ],
                angle: 19 + Double(tilt.width) * 3,
                offset: CGSize(width: tilt.width * w * 0.24, height: 0)
            )
            .blendMode(.screen)

            featheredBand(
                size: size,
                widthFraction: 0.22,
                stops: [
                    .init(color: .white.opacity(0), location: 0),
                    .init(color: .white.opacity(peakSharp * 0.24), location: 0.28),
                    .init(color: .white.opacity(peakSharp), location: 0.50),
                    .init(color: .white.opacity(peakSharp * 0.24), location: 0.72),
                    .init(color: .white.opacity(0), location: 1),
                ],
                angle: 21 - Double(tilt.width) * 3,
                offset: CGSize(width: -tilt.width * w * 0.22, height: 0)
            )
            .blendMode(.screen)
        }
    }

    // MARK: Helpers

    private func featheredBand(size: CGSize, widthFraction: CGFloat, stops: [Gradient.Stop], angle: Double, offset: CGSize) -> some View {
        Rectangle()
            .fill(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing))
            .frame(width: size.width * widthFraction, height: size.height * 1.9)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .white.opacity(0.65), location: 0.16),
                        .init(color: .white, location: 0.32),
                        .init(color: .white, location: 0.68),
                        .init(color: .white.opacity(0.65), location: 0.84),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .rotationEffect(.degrees(angle))
            .offset(offset)
    }
}

/// Fine dual-harmonic anisotropic brushed-metal micro-grain (rendered only for the visible hero card).
struct BrushedMetalGrain: View {
    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 0
            var i = 0
            while y < size.height {
                let hash = (i &* 37 &+ 13) % 7
                if hash == 0 || hash == 3 {
                    let alpha: Double = hash == 0 ? 0.055 : 0.028
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.5)), with: .color(.white.opacity(alpha)))
                } else if hash == 5 {
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.5)), with: .color(.black.opacity(0.045)))
                }
                y += 1.5
                i += 1
            }
        }
        .blendMode(.softLight)
        .allowsHitTesting(false)
    }
}

// MARK: - Card Switch Animations & Optical Effects

/// Asymmetric 3D card-flip/slide modifier used when switching cards in preview stages.
private struct CardSwitchModifier: ViewModifier {
    let offsetX: CGFloat
    let offsetY: CGFloat
    let angleY: Double
    let angleZ: Double
    let scale: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .rotationEffect(.degrees(angleZ))
            .rotation3DEffect(.degrees(angleY), axis: (x: 0, y: 1, z: 0), perspective: 0.42)
            .offset(x: offsetX, y: offsetY)
            .opacity(opacity)
    }
}

extension AnyTransition {
    /// Physical 3D deck transition tailored for landscape 1536:969 cards.
    static func cardSwitch(direction: Int, reduceMotion: Bool, travel: CGFloat = 96) -> AnyTransition {
        if reduceMotion {
            return .opacity
        }
        let dir: CGFloat = direction >= 0 ? 1 : -1
        let d: Double = direction >= 0 ? 1 : -1
        return .asymmetric(
            insertion: .modifier(
                active: CardSwitchModifier(
                    offsetX: dir * travel,
                    offsetY: -8,
                    angleY: d * 22,
                    angleZ: d * 3.5,
                    scale: 0.89,
                    opacity: 0
                ),
                identity: CardSwitchModifier(
                    offsetX: 0, offsetY: 0, angleY: 0, angleZ: 0, scale: 1, opacity: 1
                )
            ),
            removal: .modifier(
                active: CardSwitchModifier(
                    offsetX: -dir * travel * 0.92,
                    offsetY: 6,
                    angleY: -d * 18,
                    angleZ: -d * 2.8,
                    scale: 0.87,
                    opacity: 0
                ),
                identity: CardSwitchModifier(
                    offsetX: 0, offsetY: 0, angleY: 0, angleZ: 0, scale: 1, opacity: 1
                )
            )
        )
    }
}

/// One-shot feathered optical sheen + rim flash that sweeps across a card whenever `trigger` increments.
/// Zero idle cost: completely invisible when resting.
struct CardSwitchSheenOverlay: View {
    let trigger: Int
    let direction: Int
    let effect: CardEffect
    var isDarkCard: Bool = true
    var cornerRadius: CGFloat = Theme.cardCornerDetail
    var fireOnAppear: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0
    @State private var activeSweep = false
    @State private var sweepTask: Task<Void, Never>?

    var body: some View {
        Group {
            if activeSweep && !reduceMotion {
                GeometryReader { geo in
                    let w = max(geo.size.width, 1)
                    let h = max(geo.size.height, 1)
                    let dir: CGFloat = direction >= 0 ? 1 : -1
                    let xOffset = dir * (progress - 0.5) * w * 2.15
                    let envelope = sin(Double(progress) * .pi)
                    let peak = effectPeak * envelope

                    ZStack {
                        if effect != .none {
                            band(width: w * (effect == .metal ? 0.34 : 0.62), height: h * 1.9, peak: peak)
                                .rotationEffect(.degrees(effect == .metal ? 18 : 24))
                                .offset(x: xOffset)
                                .blendMode(isDarkCard ? .screen : .overlay)

                            if effect == .metal {
                                band(width: w * 0.14, height: h * 1.9, peak: peak * 0.85)
                                    .rotationEffect(.degrees(21))
                                    .offset(x: xOffset - dir * w * 0.18)
                                    .blendMode(.screen)
                            }
                        }
                    }
                    .frame(width: w, height: h)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            if fireOnAppear && trigger > 0 {
                fireSweep()
            }
        }
        .onChange(of: trigger) { _, _ in
            fireSweep()
        }
        .onDisappear {
            sweepTask?.cancel()
        }
    }

    private var effectPeak: Double {
        switch effect {
        case .none: 0
        case .gloss: isDarkCard ? 0.38 : 0.28
        case .holo: isDarkCard ? 0.46 : 0.36
        case .metal: isDarkCard ? 0.42 : 0.30
        }
    }

    private func band(width: CGFloat, height: CGFloat, peak: Double) -> some View {
        let stops: [Gradient.Stop] = {
            if effect == .holo {
                return [
                    .init(color: Color(hex: "#FFBFE1").opacity(0), location: 0.0),
                    .init(color: Color(hex: "#FFECB8").opacity(peak * 0.45), location: 0.24),
                    .init(color: Color(hex: "#94F5DE").opacity(peak * 0.92), location: 0.46),
                    .init(color: Color(hex: "#9BCCFF").opacity(peak), location: 0.56),
                    .init(color: Color(hex: "#D4BCFF").opacity(peak * 0.42), location: 0.78),
                    .init(color: Color(hex: "#D4BCFF").opacity(0), location: 1.0),
                ]
            }
            return [
                .init(color: .white.opacity(0), location: 0.0),
                .init(color: .white.opacity(peak * 0.28), location: 0.26),
                .init(color: .white.opacity(peak), location: 0.50),
                .init(color: .white.opacity(peak * 0.28), location: 0.74),
                .init(color: .white.opacity(0), location: 1.0),
            ]
        }()

        return Rectangle()
            .fill(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing))
            .frame(width: width, height: height)
    }

    private func fireSweep() {
        sweepTask?.cancel()
        guard !reduceMotion else {
            activeSweep = false
            return
        }
        progress = 0
        activeSweep = true
        sweepTask = Task { @MainActor in
            // Let SwiftUI commit the initial frame before interpolating 0 -> 1.
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.62)) {
                progress = 1
            }
            try? await Task.sleep(nanoseconds: 660_000_000)
            guard !Task.isCancelled else { return }
            activeSweep = false
            progress = 0
        }
    }
}

/// Soft radial ambient bloom pulse behind the card when switching to a card with a new dominant hue.
struct CardSwitchHaloOverlay: View {
    let trigger: Int
    let color: Color
    var isDarkStage: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: CGFloat = 0.85
    @State private var opacity: Double = 0
    @State private var task: Task<Void, Never>?

    var body: some View {
        Ellipse()
            .fill(
                RadialGradient(
                    colors: [
                        color.opacity(isDarkStage ? 0.55 : 0.34),
                        color.opacity(isDarkStage ? 0.16 : 0.08),
                        .clear,
                    ],
                    center: .center,
                    startRadius: 12,
                    endRadius: 230
                )
            )
            .scaleEffect(scale)
            .opacity(opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: trigger) { _, _ in
                pulse()
            }
            .onDisappear {
                task?.cancel()
            }
    }

    private func pulse() {
        task?.cancel()
        guard !reduceMotion else {
            opacity = 0
            return
        }
        scale = 0.84
        opacity = 0.95
        task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.68, bounce: 0.14)) {
                scale = 1.18
            }
            withAnimation(.easeOut(duration: 0.72)) {
                opacity = 0
            }
            try? await Task.sleep(nanoseconds: 760_000_000)
            guard !Task.isCancelled else { return }
            scale = 0.85
        }
    }
}
