import SwiftUI
import UIKit

// MARK: - App Version

enum AppVersion {
    static var short: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    }

    static var display: String {
        (build == short || build.isEmpty) ? short : "\(short) (\(build))"
    }

    static var formattedWithBuildType: String {
        #if DEBUG
            return "\(display) · Debug"
        #else
            return display
        #endif
    }
}

// MARK: - Page Container

struct SettingsPageScrollContainer<Content: View>: View {
    var spacing: CGFloat = 22
    var bottomPadding: CGFloat = 36
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                content()
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.top, 12)
            .padding(.bottom, bottomPadding)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .softTopNavigationEdge()
        .scrollIndicators(.hidden)
        .background(Theme.bgBase.ignoresSafeArea())
    }
}

// MARK: - Section Card Container

struct SettingsSection<Content: View>: View {
    let title: LocalizedStringKey?
    var trailing: String? = nil
    var footer: LocalizedStringKey? = nil
    var contentPadding: CGFloat = 0
    @ViewBuilder var content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if title != nil || trailing != nil {
                HStack(alignment: .firstTextBaseline) {
                    if let title {
                        Text(title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: 8)
                    if let trailing {
                        Text(verbatim: trailing)
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .padding(.horizontal, 6)
            }

            VStack(spacing: 0) {
                content()
            }
            .padding(contentPadding)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                    .strokeBorder(
                        colorScheme == .dark ? Theme.cardRing : Theme.separator,
                        lineWidth: 0.6
                    )
            }
            .shadow(color: Theme.panelShadow, radius: 10, x: 0, y: 3)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))

            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(Theme.textTertiary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
                    .padding(.top, 1)
            }
        }
    }
}

// MARK: - Row Primitives

struct SettingsDivider: View {
    var leadingInset: CGFloat = 56

    var body: some View {
        Rectangle()
            .fill(Theme.separator.opacity(0.85))
            .frame(height: 0.5)
            .padding(.leading, leadingInset)
            .accessibilityHidden(true)
    }
}

struct SettingsIconWell: View {
    let systemImage: String
    let tint: Color
    var size: CGFloat = 30
    var prominent: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let cornerRadius = size * 0.29
        ZStack {
            if prominent {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(tint.gradient)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(tint.opacity(colorScheme == .dark ? 0.20 : 0.11))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(tint.opacity(colorScheme == .dark ? 0.18 : 0.10), lineWidth: 0.5)
                    }
            }
            Image(systemName: systemImage)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(prominent ? Color.white : tint)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct SettingsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.surfaceMuted.opacity(0.75) : Color.clear)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SettingsRowContent<Accessory: View>: View {
    var icon: String? = nil
    var iconTint: Color = Theme.accent
    var title: String
    var subtitle: String? = nil
    var titleColor: Color = Theme.textPrimary
    var isLoading: Bool = false
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 12) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 30, height: 30)
            } else if let icon {
                SettingsIconWell(systemImage: icon, tint: iconTint)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.body)
                    .foregroundStyle(titleColor)
                    .fixedSize(horizontal: false, vertical: true)

                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            accessory()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, subtitle == nil ? 11 : 10)
        .frame(minHeight: 48, alignment: .center)
        .contentShape(.rect)
    }
}

extension SettingsRowContent where Accessory == EmptyView {
    init(
        icon: String? = nil,
        iconTint: Color = Theme.accent,
        title: String,
        subtitle: String? = nil,
        titleColor: Color = Theme.textPrimary,
        isLoading: Bool = false
    ) {
        self.icon = icon
        self.iconTint = iconTint
        self.title = title
        self.subtitle = subtitle
        self.titleColor = titleColor
        self.isLoading = isLoading
        self.accessory = { EmptyView() }
    }
}

struct SettingsChevron: View {
    var systemImage: String = "chevron.right"

    var body: some View {
        Image(systemName: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.textTertiary.opacity(0.75))
            .accessibilityHidden(true)
    }
}

// MARK: - Custom Smooth Segmented Control

struct SettingsSegmentedControl<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var accessibilityTitle: String = ""
    var compact: Bool = false

    @Namespace private var highlightNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = option == selection
                Button {
                    guard option != selection else { return }
                    withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                        selection = option
                    }
                } label: {
                    Text(verbatim: label(option))
                        .font((compact ? Font.footnote : Font.subheadline).weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, compact ? 8 : 10)
                        .padding(.vertical, compact ? 6 : 7)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(colorScheme == .dark ? Theme.surfaceElevated : Theme.surface)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(
                                                colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06),
                                                lineWidth: 0.5
                                            )
                                    }
                                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.08), radius: 3, x: 0, y: 1)
                                    .matchedGeometryEffect(id: "segmentThumb", in: highlightNamespace)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityTitle)
    }
}

// MARK: - Visual Appearance Option Card

struct AppearanceThemePicker: View {
    @Binding var selection: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Option: Identifiable {
        let id: String
        let titleKey: LocalizedStringKey
    }

    private let options: [Option] = [
        .init(id: "system", titleKey: "settings.appearance.system"),
        .init(id: "light", titleKey: "settings.appearance.light"),
        .init(id: "dark", titleKey: "settings.appearance.dark"),
    ]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(options) { option in
                let isSelected = selection == option.id
                Button {
                    guard selection != option.id else { return }
                    Haptics.selection()
                    withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                        selection = option.id
                    }
                } label: {
                    VStack(spacing: 9) {
                        thumbnail(for: option.id)
                            .frame(height: 62)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Theme.cardRing, lineWidth: 0.6)
                            }
                            .padding(3)
                            .overlay {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .strokeBorder(Theme.accent, lineWidth: 2)
                                }
                            }
                            .shadow(
                                color: isSelected ? Theme.accent.opacity(0.14) : .clear,
                                radius: 5,
                                x: 0,
                                y: 2
                            )

                        HStack(spacing: 4) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(isSelected ? Theme.accent : Theme.textTertiary.opacity(0.55))
                                .contentTransition(.symbolEffect(.replace))
                            Text(option.titleKey)
                                .font(.caption.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(ChipPressButtonStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(12)
    }

    @ViewBuilder
    private func thumbnail(for mode: String) -> some View {
        switch mode {
        case "light":
            miniScreen(
                bg: Color(hex: "#F4F7FA"),
                card: Color(hex: "#FFFFFF"),
                bar: Color(hex: "#175E83"),
                ink: Color(hex: "#0E151B").opacity(0.18)
            )
        case "dark":
            miniScreen(
                bg: Color(hex: "#0E1116"),
                card: Color(hex: "#1D222B"),
                bar: Color(hex: "#6FB7DA"),
                ink: Color.white.opacity(0.22)
            )
        default:
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    miniScreen(
                        bg: Color(hex: "#0E1116"),
                        card: Color(hex: "#1D222B"),
                        bar: Color(hex: "#6FB7DA"),
                        ink: Color.white.opacity(0.22)
                    )
                    miniScreen(
                        bg: Color(hex: "#F4F7FA"),
                        card: Color(hex: "#FFFFFF"),
                        bar: Color(hex: "#175E83"),
                        ink: Color(hex: "#0E151B").opacity(0.18)
                    )
                    .mask(alignment: .leading) {
                        Path { path in
                            path.move(to: .zero)
                            path.addLine(to: CGPoint(x: geo.size.width * 0.62, y: 0))
                            path.addLine(to: CGPoint(x: geo.size.width * 0.38, y: geo.size.height))
                            path.addLine(to: CGPoint(x: 0, y: geo.size.height))
                            path.closeSubpath()
                        }
                    }
                }
            }
        }
    }

    private func miniScreen(bg: Color, card: Color, bar: Color, ink: Color) -> some View {
        ZStack {
            bg
            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [bar, bar.opacity(0.68)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(height: 24)
                    .overlay(alignment: .bottomLeading) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(.white.opacity(0.55))
                            .frame(width: 14, height: 3)
                            .padding(4)
                    }

                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(ink).frame(height: 3.5)
                    Capsule().fill(ink.opacity(0.6)).frame(width: 28, height: 3)
                }
                .padding(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(card, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .padding(7)
        }
    }
}

// MARK: - Interactive Optical Effect Preview Stage

struct OpticalEffectPreviewStage: View {
    @Binding var selectedEffectRaw: String
    let sampleCard: Card?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var previewTilt: CGSize = .zero
    @State private var sweepGeneration = 0

    private var activeEffect: CardEffect {
        CardEffect(rawValue: selectedEffectRaw) ?? .gloss
    }

    private var effectBinding: Binding<CardEffect> {
        Binding(
            get: { activeEffect },
            set: { newEffect in
                guard newEffect.rawValue != selectedEffectRaw else { return }
                selectedEffectRaw = newEffect.rawValue
                Haptics.selection()
                sweepGeneration += 1
            }
        )
    }

    private var isDarkCard: Bool {
        if let sampleCard {
            return AmbientTint.isDarkCard(sampleCard.dominantColorHex)
        }
        return true
    }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.bgStage.opacity(colorScheme == .dark ? 0.72 : 0.85))
                    .overlay {
                        RadialGradient(
                            colors: [
                                AmbientTint.color(for: sampleCard?.dominantColorHex)
                                    .opacity(colorScheme == .dark ? 0.34 : 0.20),
                                .clear,
                            ],
                            center: .center,
                            startRadius: 8,
                            endRadius: 165
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.separator.opacity(colorScheme == .dark ? 0.6 : 0.8), lineWidth: 0.5)
                    }
                    .frame(height: 152)

                cardSurface
                    .frame(width: 188)
                    .overlay {
                        CardEffectsOverlay(
                            effect: activeEffect,
                            tilt: previewTilt,
                            isDarkCard: isDarkCard,
                            cornerRadius: 12
                        )
                    }
                    .rotation3DEffect(
                        .degrees(reduceMotion ? 0 : Double(previewTilt.width) * 7.5),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: 0.55
                    )
                    .rotation3DEffect(
                        .degrees(reduceMotion ? 0 : Double(-previewTilt.height) * 5.5),
                        axis: (x: 1, y: 0, z: 0),
                        perspective: 0.55
                    )
                    .shadow(
                        color: .black.opacity(colorScheme == .dark ? 0.50 : 0.22),
                        radius: 16,
                        x: reduceMotion ? 0 : previewTilt.width * -6,
                        y: 8
                    )
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard !reduceMotion else { return }
                                let tx = clampTilt(value.translation.width / 80)
                                let ty = clampTilt(value.translation.height / 54)
                                previewTilt = CGSize(width: tx, height: ty)
                            }
                            .onEnded { _ in
                                withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                                    previewTilt = restingTilt(for: activeEffect)
                                }
                            }
                    )
                    .accessibilityLabel(Text(verbatim: activeEffect.label))
                    .accessibilityHint("settings.browsing.effect_preview_hint")
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 2)

            VStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("settings.browsing.default_effect")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("settings.browsing.effect_preview_hint")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }

                SettingsSegmentedControl(
                    options: CardEffect.menuOrder,
                    selection: effectBinding,
                    label: { $0.label },
                    accessibilityTitle: String(localized: "settings.browsing.default_effect"),
                    compact: true
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .task(id: "\(activeEffect.rawValue)-\(sweepGeneration)") {
            guard activeEffect != .none else {
                withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                    previewTilt = .zero
                }
                return
            }
            if reduceMotion {
                previewTilt = restingTilt(for: activeEffect)
                return
            }
            previewTilt = CGSize(width: -0.92, height: -0.35)
            withAnimation(.easeInOut(duration: 0.72)) {
                previewTilt = CGSize(width: 0.88, height: 0.30)
            }
            try? await Task.sleep(for: .milliseconds(740))
            guard !Task.isCancelled else { return }
            withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                previewTilt = restingTilt(for: activeEffect)
            }
        }
    }

    private func restingTilt(for effect: CardEffect) -> CGSize {
        effect == .none ? .zero : CGSize(width: 0.42, height: -0.24)
    }

    @ViewBuilder
    private var cardSurface: some View {
        if let sampleCard {
            RemoteCardImage(card: sampleCard, variant: .w640, cornerRadius: 12, showsRing: true)
        } else {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#193954"), Color(hex: "#0D1B2A")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "wave.3.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(12)
                }
                .overlay(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "#E8C97F"), Color(hex: "#B58F3E")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 24, height: 18)
                        .padding(14)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.white.opacity(0.16), lineWidth: 0.6)
                }
                .aspectRatio(CardAspect.ratio, contentMode: .fit)
        }
    }
}

// MARK: - Branded Social Icon Badge

struct SocialAssetBadge: View {
    enum Icon {
        case asset(String)
        case symbol(String, tint: Color)
    }

    let icon: Icon
    var size: CGFloat = 32
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let cornerRadius = size * 0.29
        switch icon {
        case let .symbol(systemImage, tint):
            SettingsIconWell(systemImage: systemImage, tint: tint, size: size)
        case let .asset(name):
            if name == "symbol.twitter.icon" {
                let bg = Color(hex: "#16181D")
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(bg)
                    XBrandMark(cutoutColor: bg)
                        .frame(width: size * 0.50, height: size * 0.50)
                }
                .frame(width: size, height: size)
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.white.opacity(colorScheme == .dark ? 0.18 : 0), lineWidth: 0.6)
                }
            } else if name == "Telegramicon" {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color(hex: "#199CE2").opacity(colorScheme == .dark ? 0.22 : 0.12))
                    Image(name)
                        .resizable()
                        .scaledToFit()
                        .frame(width: size * 0.72, height: size * 0.72)
                }
                .frame(width: size, height: size)
            } else {
                Image(name)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                    }
            }
        }
    }
}

private struct XBrandMark: View {
    let cutoutColor: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let stroke = max(w * 0.095, 1.3)

            // Secondary thin slash (top-right to bottom-left).
            var thin = Path()
            thin.move(to: CGPoint(x: w * 0.89, y: h * 0.08))
            thin.addLine(to: CGPoint(x: w * 0.11, y: h * 0.92))
            context.stroke(thin, with: .color(.white), style: StrokeStyle(lineWidth: stroke, lineCap: .square))

            // Primary hollow band (top-left to bottom-right).
            var band = Path()
            band.move(to: CGPoint(x: w * 0.06, y: h * 0.08))
            band.addLine(to: CGPoint(x: w * 0.31, y: h * 0.08))
            band.addLine(to: CGPoint(x: w * 0.94, y: h * 0.92))
            band.addLine(to: CGPoint(x: w * 0.69, y: h * 0.92))
            band.closeSubpath()

            context.fill(band, with: .color(cutoutColor))
            context.stroke(band, with: .color(.white), style: StrokeStyle(lineWidth: stroke, lineJoin: .miter))
        }
        .accessibilityHidden(true)
    }
}
