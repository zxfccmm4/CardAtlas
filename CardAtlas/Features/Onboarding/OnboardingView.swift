import SwiftUI

/// One-screen, skippable first-launch welcome showcasing real featured cards
/// with a staggered fan-out spring entrance.
struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let dataDate: String
    let onContinue: () -> Void

    @State private var revealed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("onboarding.skip", action: onContinue)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                    .buttonStyle(ChipPressButtonStyle())
            }
            .padding(.top, 8)

            Spacer(minLength: 12)

            fanIllustration
                .padding(.bottom, 34)

            VStack(spacing: 12) {
                Text(verbatim: String(format: String(localized: "onboarding.title_format"), locale: .current, (13_194).formatted(.number.locale(.current))))
                    .font(AppFont.detailTitle)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .opacity(revealed ? 1 : 0)
                    .offset(y: revealed || reduceMotion ? 0 : 14)
                    .animation(AppMotion.resolve(AppMotion.smooth.delay(0.22), reduceMotion: reduceMotion), value: revealed)

                Text("onboarding.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .opacity(revealed ? 1 : 0)
                    .offset(y: revealed || reduceMotion ? 0 : 14)
                    .animation(AppMotion.resolve(AppMotion.smooth.delay(0.30), reduceMotion: reduceMotion), value: revealed)
            }

            Spacer(minLength: 16)

            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(Theme.textTertiary)
                    Text(verbatim: dataDate.isEmpty
                        ? String(localized: "onboarding.notice")
                        : String(format: String(localized: "onboarding.notice_with_date_format"), locale: .current, dataDate))
                        .font(.footnote)
                        .foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.leading)
                }
                .padding(12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))

                Button {
                    Haptics.impact(.medium, intensity: 0.85)
                    onContinue()
                } label: {
                    Text("onboarding.cta")
                        .font(AppFont.cta)
                        .foregroundStyle(Theme.onAccentFill)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Theme.accentFill, in: RoundedRectangle(cornerRadius: Theme.Radius.cta, style: .continuous))
                }
                .buttonStyle(CardPressButtonStyle(pressedScale: 0.975))
            }
            .opacity(revealed ? 1 : 0)
            .offset(y: revealed || reduceMotion ? 0 : 16)
            .animation(AppMotion.resolve(AppMotion.smooth.delay(0.38), reduceMotion: reduceMotion), value: revealed)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .background(
            ZStack {
                Theme.bgBase
                RadialGradient(
                    colors: [Theme.accent.opacity(0.10), .clear],
                    center: UnitPoint(x: 0.5, y: 0.34),
                    startRadius: 20,
                    endRadius: 340
                )
            }
            .ignoresSafeArea()
        )
        .onAppear {
            if reduceMotion {
                revealed = true
            } else {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 60_000_000)
                    revealed = true
                }
            }
        }
    }

    private var fanIllustration: some View {
        let featured = app.catalogStore.catalog?.featuredCards ?? []
        let leftCard = featured.indices.contains(1) ? featured[1] : nil
        let rightCard = featured.indices.contains(2) ? featured[2] : nil
        let centerCard = featured.first

        return ZStack {
            fanCard(
                card: leftCard,
                fallbackColors: [Color(hex: "#172D51"), Color(hex: "#0D1A33")],
                width: 248,
                targetOffset: CGSize(width: -36, height: 18),
                targetAngle: -11,
                delay: 0.14
            )
            fanCard(
                card: rightCard,
                fallbackColors: [Color(hex: "#6FB7DA"), Color(hex: "#175E83")],
                width: 248,
                targetOffset: CGSize(width: 38, height: 20),
                targetAngle: 10,
                delay: 0.22
            )
            fanCard(
                card: centerCard,
                fallbackColors: [Color(hex: "#23272E"), Color(hex: "#0B0D10")],
                width: 266,
                targetOffset: CGSize(width: 0, height: -10),
                targetAngle: -1,
                delay: 0.04,
                isCenter: true
            )
        }
        .frame(height: 230)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func fanCard(card: Card?, fallbackColors: [Color], width: CGFloat, targetOffset: CGSize, targetAngle: Double, delay: Double, isCenter: Bool = false) -> some View {
        let corner: CGFloat = 17
        Group {
            if let card {
                RemoteCardImage(card: card, variant: .w640, cornerRadius: corner, showsRing: true)
            } else {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(LinearGradient(colors: fallbackColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                    .aspectRatio(CardAspect.ratio, contentMode: .fit)
            }
        }
        .frame(width: width)
        .shadow(color: .black.opacity(isCenter ? 0.28 : 0.16), radius: isCenter ? 24 : 16, x: 0, y: isCenter ? 14 : 8)
        .rotationEffect(.degrees(revealed ? targetAngle : 0))
        .offset(revealed ? targetOffset : CGSize(width: 0, height: 14))
        .scaleEffect(revealed ? (isCenter ? 1.02 : 0.92) : 0.84)
        .opacity(revealed ? 1 : 0)
        .animation(AppMotion.resolve(AppMotion.gentle.delay(delay), reduceMotion: reduceMotion), value: revealed)
    }
}
