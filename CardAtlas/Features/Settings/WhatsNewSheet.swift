import SwiftUI

struct WhatsNewSheet: View {
    let catalogCount: Int
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var revealed = false

    private struct Feature: Identifiable {
        let id: String
        let symbol: String
        let tint: Color
        let title: String
        let body: String
    }

    private var features: [Feature] {
        [
            Feature(
                id: "wallet_skin",
                symbol: "wallet.pass.fill",
                tint: .blue,
                title: String(localized: "about.whats_new.item1.title"),
                body: String(localized: "about.whats_new.item1.body")
            ),
            Feature(
                id: "wallet_deck",
                symbol: "rectangle.stack.fill",
                tint: .orange,
                title: String(localized: "about.whats_new.item2.title"),
                body: String(localized: "about.whats_new.item2.body")
            ),
            Feature(
                id: "scroll_blur",
                symbol: "slider.horizontal.3",
                tint: .teal,
                title: String(localized: "about.whats_new.item3.title"),
                body: String(localized: "about.whats_new.item3.body")
            ),
            Feature(
                id: "zoom",
                symbol: "arrow.up.left.and.arrow.down.right",
                tint: .indigo,
                title: String(localized: "about.whats_new.item4.title"),
                body: String(localized: "about.whats_new.item4.body")
            ),
            Feature(
                id: "multilingual",
                symbol: "globe",
                tint: .purple,
                title: String(localized: "about.whats_new.item5.title"),
                body: String(
                    format: String(localized: "about.whats_new.item5.body_format"),
                    locale: .current,
                    Formatters.compact(catalogCount)
                )
            ),
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    heroStage
                        .padding(.top, 8)
                        .padding(.bottom, 16)

                    VStack(spacing: 10) {
                        Text(verbatim: "v\(AppVersion.short)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Theme.accentSoft, in: Capsule())

                        Text(
                            verbatim: String(
                                format: String(localized: "about.whats_new.header_format"),
                                locale: .current,
                                AppVersion.short
                            )
                        )
                        .font(.title.bold())
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 20)
                    .opacity(revealed ? 1 : 0)
                    .offset(y: revealed || reduceMotion ? 0 : 12)
                    .animation(AppMotion.resolve(AppMotion.smooth.delay(0.14), reduceMotion: reduceMotion), value: revealed)

                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(Array(features.enumerated()), id: \.element.id) { index, item in
                            featureRow(item)
                                .opacity(revealed ? 1 : 0)
                                .offset(y: revealed || reduceMotion ? 0 : 14)
                                .animation(
                                    AppMotion.resolve(
                                        AppMotion.smooth.delay(0.20 + Double(index) * 0.06),
                                        reduceMotion: reduceMotion
                                    ),
                                    value: revealed
                                )
                        }

                        selfSignNote
                            .padding(.top, 4)
                            .opacity(revealed ? 1 : 0)
                            .offset(y: revealed || reduceMotion ? 0 : 14)
                            .animation(
                                AppMotion.resolve(
                                    AppMotion.smooth.delay(0.20 + Double(features.count) * 0.06),
                                    reduceMotion: reduceMotion
                                ),
                                value: revealed
                            )
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 26)
                    .padding(.bottom, 28)
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .softTopNavigationEdge()
            .scrollIndicators(.hidden)
            .background(backdrop.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton(style: .close) {
                        dismiss()
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomCTA
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .onAppear {
            if reduceMotion {
                revealed = true
            } else {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(50))
                    revealed = true
                }
            }
        }
    }

    private var backdrop: some View {
        ZStack {
            Theme.bgBase
            RadialGradient(
                colors: [
                    Theme.accent.opacity(colorScheme == .dark ? 0.18 : 0.10),
                    .clear,
                ],
                center: UnitPoint(x: 0.5, y: 0.14),
                startRadius: 20,
                endRadius: 300
            )
        }
    }

    private var heroStage: some View {
        let featured = app.catalogStore.catalog?.featuredCards ?? []
        let leftCard = featured.indices.contains(1) ? featured[1] : nil
        let rightCard = featured.indices.contains(2) ? featured[2] : nil
        let centerCard = featured.first

        return ZStack {
            fanCard(
                card: leftCard,
                fallback: [Color(hex: "#173352"), Color(hex: "#0D1E33")],
                width: 146,
                targetOffset: CGSize(width: -58, height: 10),
                targetAngle: -12,
                delay: 0.10
            )
            fanCard(
                card: rightCard,
                fallback: [Color(hex: "#5AA9CE"), Color(hex: "#175E83")],
                width: 146,
                targetOffset: CGSize(width: 58, height: 10),
                targetAngle: 12,
                delay: 0.14
            )
            fanCard(
                card: centerCard,
                fallback: [Color(hex: "#272E3A"), Color(hex: "#10141B")],
                width: 158,
                targetOffset: CGSize(width: 0, height: -4),
                targetAngle: -1,
                delay: 0.04,
                isCenter: true
            )

            Image("CardAtlasLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 50, height: 50)
                .clipShape(.rect(cornerRadius: 50 * 0.2237, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 50 * 0.2237, style: .continuous)
                        .strokeBorder(.white.opacity(colorScheme == .dark ? 0.22 : 0.65), lineWidth: 1.5)
                }
                .shadow(color: .black.opacity(0.28), radius: 12, y: 6)
                .offset(y: 42)
                .scaleEffect(revealed || reduceMotion ? 1 : 0.72)
                .opacity(revealed ? 1 : 0)
                .animation(AppMotion.resolve(AppMotion.stage.delay(0.18), reduceMotion: reduceMotion), value: revealed)
        }
        .frame(height: 152)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func fanCard(
        card: Card?,
        fallback: [Color],
        width: CGFloat,
        targetOffset: CGSize,
        targetAngle: Double,
        delay: Double,
        isCenter: Bool = false
    ) -> some View {
        let corner: CGFloat = 11
        Group {
            if let card {
                RemoteCardImage(card: card, variant: .w640, cornerRadius: corner, showsRing: true)
            } else {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(LinearGradient(colors: fallback, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(.white.opacity(0.16), lineWidth: 0.6)
                    }
                    .aspectRatio(CardAspect.ratio, contentMode: .fit)
            }
        }
        .frame(width: width)
        .shadow(color: .black.opacity(colorScheme == .dark ? (isCenter ? 0.48 : 0.30) : (isCenter ? 0.22 : 0.14)), radius: isCenter ? 18 : 12, y: isCenter ? 10 : 6)
        .rotationEffect(.degrees(revealed ? targetAngle : 0))
        .offset(revealed ? targetOffset : CGSize(width: 0, height: 10))
        .scaleEffect(revealed ? 1 : 0.86)
        .opacity(revealed ? 1 : 0)
        .animation(AppMotion.resolve(AppMotion.gentle.delay(delay), reduceMotion: reduceMotion), value: revealed)
    }

    private func featureRow(_ item: Feature) -> some View {
        HStack(alignment: .top, spacing: 15) {
            SettingsIconWell(systemImage: item.symbol, tint: item.tint, size: 42)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.title)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(verbatim: item.body)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var selfSignNote: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(.orange)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text("about.whats_new.selfsign.title")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)

                Text("about.whats_new.selfsign.body")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.orange.opacity(colorScheme == .dark ? 0.14 : 0.09), in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                .strokeBorder(Color.orange.opacity(colorScheme == .dark ? 0.30 : 0.24), lineWidth: 0.6)
        }
    }

    private var bottomCTA: some View {
        VStack(spacing: 0) {
            Button {
                Haptics.impact(.light, intensity: 0.7)
                dismiss()
            } label: {
                Text("common.done")
                    .font(AppFont.cta)
                    .foregroundStyle(Theme.onAccentFill)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.accentFill, in: RoundedRectangle(cornerRadius: Theme.Radius.cta, style: .continuous))
            }
            .buttonStyle(CardPressButtonStyle(pressedScale: 0.975))
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background {
            LinearGradient(
                stops: [
                    .init(color: Theme.bgBase.opacity(0), location: 0),
                    .init(color: Theme.bgBase.opacity(0.92), location: 0.28),
                    .init(color: Theme.bgBase, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .padding(.top, -18)
            .ignoresSafeArea(edges: .bottom)
        }
    }
}
