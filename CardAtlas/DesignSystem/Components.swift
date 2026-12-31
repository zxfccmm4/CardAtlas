import SwiftUI
import UIKit

struct ToastPayload: Equatable, Sendable {
    let id = UUID()
    let message: String
    var symbol: String? = nil
    var isDestructive: Bool = false

    static func == (lhs: ToastPayload, rhs: ToastPayload) -> Bool {
        lhs.id == rhs.id
    }
}

private struct BottomChromeInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 86
}

extension EnvironmentValues {
    var bottomChromeInset: CGFloat {
        get { self[BottomChromeInsetKey.self] }
        set { self[BottomChromeInsetKey.self] = newValue }
    }
}

struct EmptyStateView<Actions: View>: View {
    let systemImage: String
    let title: String
    let message: String
    @ViewBuilder var actions: () -> Actions

    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 40

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: min(iconSize, 64), weight: .light))
                .foregroundStyle(Theme.textTertiary)
                .padding(.bottom, 2)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
            actions()
                .padding(.top, 8)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

/// Small pill chip used for filters, themes, and metadata tags.
struct ChipButton: View {
    let title: String
    var count: Int? = nil
    let selected: Bool
    var action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if let count {
                    Text(Formatters.compact(count))
                        .font(.caption.weight(.regular))
                        .foregroundStyle(selected ? Theme.bgBase.opacity(0.75) : Theme.textTertiary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
            }
            .font(AppFont.chip)
            .foregroundStyle(selected ? Theme.bgBase : Theme.textPrimary)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .frame(minHeight: 34)
            .background(selected ? Theme.textPrimary : Theme.surfaceMuted, in: Capsule())
            .animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion), value: selected)
        }
        .buttonStyle(ChipPressButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct BadgeLabel: View {
    let text: String
    var tint: BadgeTint = .neutral
    var systemImage: String? = nil

    enum BadgeTint { case neutral, accent, outlined }

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
            Text(text)
                .font(AppFont.badge)
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(backgroundColor, in: RoundedRectangle(cornerRadius: Theme.Radius.badge, style: .continuous))
        .overlay {
            if tint == .outlined {
                RoundedRectangle(cornerRadius: Theme.Radius.badge, style: .continuous)
                    .strokeBorder(Theme.separator, lineWidth: 0.5)
            }
        }
    }

    private var foregroundColor: Color {
        switch tint {
        case .accent: Theme.accent
        case .neutral, .outlined: Theme.textSecondary
        }
    }

    private var backgroundColor: Color {
        switch tint {
        case .accent: Theme.accentSoft
        case .neutral: Theme.surfaceMuted
        case .outlined: Theme.surface
        }
    }
}

/// Unified monochrome SF Symbol label for navigation-bar toolbar items (avoids `.circle` double-rings on iOS 26/27).
struct ToolbarIconLabel: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.body.weight(.medium))
            .foregroundStyle(Theme.textPrimary)
    }
}

/// Unified single-row gallery header shared across all 4 primary tabs (`首页` / `探索` / `图鉴` / `收藏`).
/// Keeps titles at identical X/Y positions, eliminates the empty large-title band, and aligns every
/// trailing Liquid Glass pill to 44pt height.
struct TabPageHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var trailing: () -> Trailing

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 30

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title)
                .font(.system(size: min(titleSize, 38), weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)

            trailing()
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }
}

/// Shared 44pt-tall Liquid Glass capsule housing 2 trailing toolbar actions (e.g. Discover / Explore).
struct TabHeaderCapsule<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 2) {
            content()
        }
        .padding(.horizontal, 4)
        .frame(height: 44)
        .appGlassSurface(in: Capsule())
    }
}

/// Standalone 44×44 Liquid Glass circular action button matching Home `...`, Favorites `+`, and Detail orbs.
struct TabHeaderOrbButton<Content: View>: View {
    let action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button {
            action()
        } label: {
            content()
                .frame(width: 44, height: 44)
                .appGlassInteractiveSurface(in: Circle())
        }
        .buttonStyle(IconPressButtonStyle())
    }
}

/// Unified dismiss/confirm toolbar button for modal sheets (`close` / `cancel` / `confirm`).
/// Uses native Liquid Glass `.close` / `.confirm` roles on iOS 26+ with clean circular fallbacks on iOS 18.
struct ToolbarCloseButton: View {
    enum Style {
        case close
        case cancel
        case confirm
    }

    var style: Style = .close
    let action: () -> Void

    private var accessibilityKey: LocalizedStringKey {
        switch style {
        case .close: "common.close"
        case .cancel: "common.cancel"
        case .confirm: "common.done"
        }
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            switch style {
            case .close, .cancel:
                Button(role: .close) {
                    Haptics.impact(.light, intensity: 0.55)
                    action()
                }
                .accessibilityLabel(accessibilityKey)
            case .confirm:
                Button(role: .confirm) {
                    Haptics.selection()
                    action()
                }
                .accessibilityLabel(accessibilityKey)
            }
        } else {
            Button {
                if style == .confirm {
                    Haptics.selection()
                } else {
                    Haptics.impact(.light, intensity: 0.55)
                }
                action()
            } label: {
                Image(systemName: style == .confirm ? "checkmark" : "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(style == .confirm ? Theme.onAccentFill : Theme.textPrimary)
                    .frame(width: 28, height: 28)
                    .background(style == .confirm ? Theme.accentFill : Theme.surfaceMuted, in: Circle())
            }
            .accessibilityLabel(accessibilityKey)
        }
    }
}

/// Consistent toolbar filter button with a clean non-clipped active count badge.
struct FilterToolbarButton: View {
    let activeCount: Int
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 5) {
                ToolbarIconLabel(systemImage: "line.3.horizontal.decrease")
                if activeCount > 0 {
                    Text("\(activeCount)")
                        .font(AppFont.badgeCount)
                        .monospacedDigit()
                        .foregroundStyle(Theme.onAccentFill)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Theme.accentFill, in: Capsule())
                        .contentTransition(.numericText())
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion), value: activeCount)
        }
        .accessibilityLabel(
            activeCount > 0
                ? String(format: String(localized: "filter.button.a11y_active_format"), locale: .current, activeCount)
                : String(localized: "filter.button.title")
        )
    }
}

/// Floating glass container used for bottom action bars (detail, filter confirm, album selection).
struct GlassActionBar<Content: View>: View {
    var horizontalPadding: CGFloat = 16
    var bottomPadding: CGFloat = 8
    var glassTint: Color? = nil
    var showsEdgeFade: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .appGlassSurface(in: Capsule(), tint: glassTint)
            .padding(.horizontal, horizontalPadding)
            .padding(.top, 6)
            .padding(.bottom, bottomPadding)
            .background(alignment: .bottom) {
                if showsEdgeFade {
                    LinearGradient(
                        stops: [
                            .init(color: Theme.bgBase.opacity(0.0), location: 0.0),
                            .init(color: Theme.bgBase.opacity(0.32), location: 0.22),
                            .init(color: Theme.bgBase.opacity(0.84), location: 0.50),
                            .init(color: Theme.bgBase.opacity(0.97), location: 0.72),
                            .init(color: Theme.bgBase, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .padding(.top, -16)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                }
            }
    }
}

struct ToastView: View {
    let payload: ToastPayload

    var body: some View {
        HStack(spacing: 6) {
            if let symbol = payload.symbol {
                Image(systemName: symbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(payload.isDestructive ? Theme.danger : Theme.accent)
            }
            Text(payload.message)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.bgBase)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.textPrimary.opacity(0.94), in: Capsule())
        .shadow(color: .black.opacity(0.18), radius: 14, x: 0, y: 6)
        .allowsHitTesting(false)
        .accessibilityAddTraits(.isStaticText)
    }
}

/// Thread-safe, zero-allocation-per-call formatters (Swift 6 Sendable).
enum Formatters {
    private static var dateStyle: Date.FormatStyle {
        Date.FormatStyle(date: .numeric, time: .omitted)
            .locale(.current)
    }

    static func compact(_ value: Int) -> String {
        guard value >= 1000 else { return "\(value)" }
        return Double(value).formatted(
            .number
                .notation(.compactName)
                .precision(.fractionLength(0...1))
                .locale(.current)
        )
    }

    static func date(_ date: Date) -> String {
        date.formatted(dateStyle)
    }

    static func bytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// User-configurable haptic intensity levels persisted in UserDefaults.
enum HapticStrength: String, CaseIterable, Identifiable, Sendable {
    case off
    case light
    case medium
    case strong

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: String(localized: "haptic.off")
        case .light: String(localized: "haptic.light")
        case .medium: String(localized: "haptic.medium")
        case .strong: String(localized: "haptic.strong")
        }
    }
}

/// MainActor haptic engine that reuses prepared generators and scales style/intensity
/// according to the user's configured `HapticStrength` (无 / 弱 / 中 / 强).
@MainActor
enum Haptics {
    static let storageKey = "hapticStrength"
    private static let legacyEnabledKey = "hapticsEnabled"
    static let defaultStrength: HapticStrength = .medium

    private static var lightImpact: UIImpactFeedbackGenerator?
    private static var softImpact: UIImpactFeedbackGenerator?
    private static var mediumImpact: UIImpactFeedbackGenerator?
    private static var rigidImpact: UIImpactFeedbackGenerator?
    private static var heavyImpact: UIImpactFeedbackGenerator?
    private static var selectionGenerator: UISelectionFeedbackGenerator?
    private static var notificationGenerator: UINotificationFeedbackGenerator?
    private static var strongSuccessTask: Task<Void, Never>?

    static var strength: HapticStrength {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: storageKey),
           let parsed = HapticStrength(rawValue: raw) {
            return parsed
        }
        // Seamless fallback for existing installs that only stored the old boolean toggle.
        if let legacy = defaults.object(forKey: legacyEnabledKey) as? Bool {
            return legacy ? .medium : .off
        }
        return defaultStrength
    }

    static func syncLegacyFlag(for strength: HapticStrength) {
        UserDefaults.standard.set(strength != .off, forKey: legacyEnabledKey)
    }

    private static func generator(for style: UIImpactFeedbackGenerator.FeedbackStyle) -> UIImpactFeedbackGenerator {
        switch style {
        case .light:
            return lightImpact ?? { let g = UIImpactFeedbackGenerator(style: .light); lightImpact = g; return g }()
        case .soft:
            return softImpact ?? { let g = UIImpactFeedbackGenerator(style: .soft); softImpact = g; return g }()
        case .medium:
            return mediumImpact ?? { let g = UIImpactFeedbackGenerator(style: .medium); mediumImpact = g; return g }()
        case .rigid:
            return rigidImpact ?? { let g = UIImpactFeedbackGenerator(style: .rigid); rigidImpact = g; return g }()
        case .heavy:
            return heavyImpact ?? { let g = UIImpactFeedbackGenerator(style: .heavy); heavyImpact = g; return g }()
        default:
            return UIImpactFeedbackGenerator(style: style)
        }
    }

    private static func resolvedStyle(
        _ style: UIImpactFeedbackGenerator.FeedbackStyle,
        intensity: CGFloat,
        for level: HapticStrength
    ) -> (UIImpactFeedbackGenerator.FeedbackStyle, CGFloat) {
        switch level {
        case .off:
            return (style, 0)
        case .light:
            let softened: UIImpactFeedbackGenerator.FeedbackStyle = {
                switch style {
                case .heavy, .rigid: return .light
                case .medium: return .soft
                default: return style
                }
            }()
            return (softened, min(max(intensity * 0.45, 0.25), 0.55))
        case .medium:
            return (style, min(max(intensity * 0.85, 0.35), 0.95))
        case .strong:
            let boosted: UIImpactFeedbackGenerator.FeedbackStyle = {
                switch style {
                case .light, .soft: return .medium
                case .medium: return .heavy
                case .rigid: return .rigid
                case .heavy: return .heavy
                default: return .heavy
                }
            }()
            return (boosted, 1.0)
        }
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat = 0.8) {
        let level = strength
        guard level != .off else { return }
        let (effectiveStyle, effectiveIntensity) = resolvedStyle(style, intensity: intensity, for: level)
        let gen = generator(for: effectiveStyle)
        gen.impactOccurred(intensity: effectiveIntensity)
        gen.prepare()
    }

    static func selection() {
        switch strength {
        case .off:
            return
        case .light:
            let gen = generator(for: .light)
            gen.impactOccurred(intensity: 0.32)
            gen.prepare()
        case .medium:
            let gen = selectionGenerator ?? { let g = UISelectionFeedbackGenerator(); selectionGenerator = g; return g }()
            gen.selectionChanged()
            gen.prepare()
        case .strong:
            let gen = generator(for: .rigid)
            gen.impactOccurred(intensity: 0.82)
            gen.prepare()
        }
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        switch strength {
        case .off:
            return
        case .light:
            let style: UIImpactFeedbackGenerator.FeedbackStyle = type == .success ? .soft : .light
            let gen = generator(for: style)
            gen.impactOccurred(intensity: type == .success ? 0.48 : 0.58)
            gen.prepare()
        case .medium:
            let gen = notificationGenerator ?? { let g = UINotificationFeedbackGenerator(); notificationGenerator = g; return g }()
            gen.notificationOccurred(type)
            gen.prepare()
        case .strong:
            if type == .success {
                // Distinct bold double-tap confirmation pulse since UINotificationFeedbackGenerator ignores intensity.
                strongSuccessTask?.cancel()
                let first = generator(for: .rigid)
                first.impactOccurred(intensity: 0.78)
                first.prepare()
                strongSuccessTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 85_000_000)
                    guard !Task.isCancelled, strength == .strong else { return }
                    let second = generator(for: .heavy)
                    second.impactOccurred(intensity: 1.0)
                    second.prepare()
                }
            } else {
                let gen = notificationGenerator ?? { let g = UINotificationFeedbackGenerator(); notificationGenerator = g; return g }()
                gen.notificationOccurred(type)
                gen.prepare()
            }
        }
    }

    /// Pre-warms Taptic generators right as a deck drag begins so the first detent has zero lag.
    static func prepareForDeckDrag() {
        guard strength != .off else { return }
        generator(for: .rigid).prepare()
        generator(for: .light).prepare()
        generator(for: .medium).prepare()
        let sel = selectionGenerator ?? { let g = UISelectionFeedbackGenerator(); selectionGenerator = g; return g }()
        sel.prepare()
    }

    /// Crisp subtle notch tick fired as each card passes the center detent during a continuous swipe.
    static func cardDetent() {
        impact(.rigid, intensity: 0.42)
    }

    /// Confident weighted snap when a flicked card settles into hero focus.
    static func cardSettle() {
        impact(.medium, intensity: 0.56)
    }

    /// Light tactile tick when a cross-axis swipe crosses its commit threshold.
    static func thresholdCross() {
        impact(.light, intensity: 0.58)
    }

    /// Crisp tactile snap used when switching cards in preview, immersive, or wander stages.
    static func cardSwitch() {
        impact(.soft, intensity: 0.88)
    }

    /// Distinct boundary bump when attempting to swipe past the first or last card.
    static func edgeBounce() {
        impact(.rigid, intensity: 0.65)
    }

    /// Slightly livelier confirmation when adding a favorite versus removing one.
    static func favorite(isFavorited: Bool) {
        if isFavorited {
            impact(.medium, intensity: 0.85)
        } else {
            impact(.light, intensity: 0.60)
        }
    }

    /// Immediate sample pulse played when the user adjusts intensity in Settings.
    static func preview(level: HapticStrength? = nil) {
        let target = level ?? strength
        guard target != .off else { return }
        let (effectiveStyle, effectiveIntensity) = resolvedStyle(.medium, intensity: 0.9, for: target)
        let gen = generator(for: effectiveStyle)
        gen.impactOccurred(intensity: effectiveIntensity)
        gen.prepare()
    }
}
