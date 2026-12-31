import SwiftUI

/// Branded CardAtlas loading view featuring a gently shuffling 1536:969 card deck,
/// feathered specular sweep, and sleek indeterminate light bar.
/// Uses `TimelineView` paused automatically when Reduce Motion is enabled.
struct LoadingView: View {
    enum Style {
        /// Full-page adaptive gallery style (used by `CatalogGate`).
        case catalog
        /// Compact dark-canvas style (used by `OriginalSizeView`).
        case darkStage
    }

    var title: String = String(localized: "loading.catalog.title")
    var subtitle: String? = String(format: String(localized: "loading.catalog.subtitle_format"), locale: .current, (13_194).formatted(.number.locale(.current)))
    var style: Style = .catalog

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDarkStage: Bool { style == .darkStage }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            content(time: t)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(subtitle.map { "\(title), \($0)" } ?? title)
    }

    private func content(time t: TimeInterval) -> some View {
        VStack(spacing: isDarkStage ? 18 : 26) {
            ZStack {
                ambientHalo(time: t)
                cardStack(time: t)
            }
            .frame(
                width: isDarkStage ? 180 : 210,
                height: isDarkStage ? 112 : 140
            )

            VStack(spacing: isDarkStage ? 6 : 8) {
                Text(title)
                    .font(isDarkStage ? .subheadline.weight(.semibold) : .headline)
                    .foregroundStyle(isDarkStage ? .white.opacity(0.92) : Theme.textPrimary)
                    .multilineTextAlignment(.center)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(isDarkStage ? .white.opacity(0.58) : Theme.textSecondary)
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                }

                if !isDarkStage {
                    shimmerBar(time: t)
                        .padding(.top, 10)
                }
            }
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !isDarkStage {
                Theme.bgBase.ignoresSafeArea()
            }
        }
    }

    private func ambientHalo(time t: TimeInterval) -> some View {
        let pulse = reduceMotion ? 1.0 : (0.94 + 0.08 * sin(t * 2.1))
        let baseColor = isDarkStage ? Color(hex: "#6FB7DA") : Theme.accent
        return Circle()
            .fill(
                RadialGradient(
                    colors: [
                        baseColor.opacity(isDarkStage ? 0.24 : 0.16),
                        baseColor.opacity(0),
                    ],
                    center: .center,
                    startRadius: 8,
                    endRadius: isDarkStage ? 88 : 108
                )
            )
            .scaleEffect(pulse)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func cardStack(time t: TimeInterval) -> some View {
        let w: CGFloat = isDarkStage ? 124 : 144
        let h: CGFloat = w / CardAspect.ratio
        let corner: CGFloat = CardAspect.detailCorner(for: w)

        // Smooth continuous orbital sway for the deck.
        let phase = t * 1.65
        let backOffsetX: CGFloat = reduceMotion ? -20 : (-20 + sin(phase + 0.9) * 5)
        let backOffsetY: CGFloat = reduceMotion ? 9 : (9 + cos(phase) * 2.5)
        let backAngle: Double = reduceMotion ? -9.5 : (-9.5 + sin(phase * 0.8) * 2.4)

        let midOffsetX: CGFloat = reduceMotion ? 18 : (18 + cos(phase + 0.4) * 5)
        let midOffsetY: CGFloat = reduceMotion ? 10 : (10 + sin(phase + 1.1) * 2.5)
        let midAngle: Double = reduceMotion ? 8.5 : (8.5 + cos(phase * 0.9) * 2.4)

        let frontLift: CGFloat = reduceMotion ? -4 : (-4 + sin(phase * 1.25) * 4.5)
        let frontTiltY: Double = reduceMotion ? 0 : sin(phase * 0.85) * 7.5
        let frontTiltX: Double = reduceMotion ? 0 : cos(phase * 0.75) * 4.0

        // Periodic diagonal sheen sweep (repeats every 1.9s).
        let sweepCycle = (t / 1.9).truncatingRemainder(dividingBy: 1.0)
        let sweepProgress = reduceMotion ? 0.5 : smoothstep(0.08, 0.86, sweepCycle)
        let sheenX = (sweepProgress - 0.5) * w * 2.1

        return ZStack {
            // Back card (left fan)
            silhouetteCard(
                width: w * 0.92,
                height: h * 0.92,
                corner: corner * 0.92,
                colors: isDarkStage
                    ? [Color.white.opacity(0.11), Color.white.opacity(0.05)]
                    : [Color(hex: "#172D51").opacity(0.22), Color(hex: "#0D1A33").opacity(0.12)],
                stroke: isDarkStage ? Color.white.opacity(0.16) : Theme.cardRingStrong
            )
            .offset(x: backOffsetX, y: backOffsetY)
            .rotationEffect(.degrees(backAngle))
            .shadow(color: .black.opacity(isDarkStage ? 0.28 : 0.08), radius: 10, x: 0, y: 6)

            // Middle card (right fan)
            silhouetteCard(
                width: w * 0.95,
                height: h * 0.95,
                corner: corner * 0.95,
                colors: isDarkStage
                    ? [Color(hex: "#6FB7DA").opacity(0.24), Color(hex: "#175E83").opacity(0.14)]
                    : [Theme.accent.opacity(0.26), Theme.accentSoft],
                stroke: isDarkStage ? Color.white.opacity(0.22) : Theme.accent.opacity(0.28)
            )
            .offset(x: midOffsetX, y: midOffsetY)
            .rotationEffect(.degrees(midAngle))
            .shadow(color: .black.opacity(isDarkStage ? 0.30 : 0.10), radius: 12, x: 0, y: 6)

            // Hero front card with subtle chip glyph and specular light sweep.
            // Use .overlay so oversized sheen never stretches the card layout beyond w × h.
            silhouetteCard(
                width: w,
                height: h,
                corner: corner,
                colors: isDarkStage
                    ? [Color(hex: "#2C333D"), Color(hex: "#151920")]
                    : [Theme.surfaceElevated, Theme.accentSoft.opacity(0.55)],
                stroke: isDarkStage ? Color.white.opacity(0.28) : Theme.cardRingStrong
            )
            .overlay {
                VStack(alignment: .leading) {
                    HStack {
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: isDarkStage
                                        ? [Color.white.opacity(0.28), Color.white.opacity(0.14)]
                                        : [Theme.accent.opacity(0.32), Theme.accent.opacity(0.18)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .strokeBorder(isDarkStage ? Color.white.opacity(0.28) : Theme.accent.opacity(0.36), lineWidth: 0.6)
                            )
                            .frame(width: w * 0.17, height: w * 0.125)
                        Spacer()
                        Image(systemName: "wave.3.right")
                            .font(.system(size: isDarkStage ? 11 : 12, weight: .semibold))
                            .foregroundStyle(isDarkStage ? Color.white.opacity(0.45) : Theme.accent.opacity(0.52))
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Capsule()
                            .fill(isDarkStage ? Color.white.opacity(0.28) : Theme.textTertiary.opacity(0.28))
                            .frame(width: w * 0.36, height: 5)
                        Capsule()
                            .fill(isDarkStage ? Color.white.opacity(0.16) : Theme.textTertiary.opacity(0.16))
                            .frame(width: w * 0.16, height: 5)
                        Spacer()
                    }
                }
                .padding(isDarkStage ? 12 : 14)
            }
            .overlay {
                if !reduceMotion {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .white.opacity(isDarkStage ? 0.12 : 0.25), location: 0.36),
                            .init(color: .white.opacity(isDarkStage ? 0.34 : 0.65), location: 0.5),
                            .init(color: .white.opacity(isDarkStage ? 0.12 : 0.25), location: 0.64),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: w * 0.52, height: h * 1.9)
                    .rotationEffect(.degrees(22))
                    .offset(x: sheenX)
                    .blendMode(isDarkStage ? .screen : .overlay)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(isDarkStage ? Color.white.opacity(0.24) : Theme.cardRingStrong, lineWidth: 0.6)
            )
            .shadow(color: .black.opacity(isDarkStage ? 0.48 : 0.14), radius: 18, x: 0, y: 10)
            .shadow(color: (isDarkStage ? Color(hex: "#6FB7DA") : Theme.accent).opacity(isDarkStage ? 0.22 : 0.14), radius: 22, x: 0, y: 8)
            .offset(y: frontLift)
            .rotation3DEffect(.degrees(frontTiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.42)
            .rotation3DEffect(.degrees(frontTiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.42)
        }
        .accessibilityHidden(true)
    }

    private func silhouetteCard(
        width: CGFloat,
        height: CGFloat,
        corner: CGFloat,
        colors: [Color],
        stroke: Color
    ) -> some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(stroke, lineWidth: 0.6)
            )
            .frame(width: width, height: height)
    }

    private func shimmerBar(time t: TimeInterval) -> some View {
        let trackWidth: CGFloat = 132
        let segmentWidth: CGFloat = 46
        let travel = trackWidth - segmentWidth
        let progress = reduceMotion ? 0.5 : (0.5 - 0.5 * cos(t * 2.4))

        return Capsule()
            .fill(Theme.surfaceMuted)
            .frame(width: trackWidth, height: 4)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Theme.accent.opacity(0.45), Theme.accent, Theme.accent.opacity(0.45)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: segmentWidth, height: 4)
                    .offset(x: travel * progress)
            }
            .clipShape(Capsule())
            .accessibilityHidden(true)
    }
}
