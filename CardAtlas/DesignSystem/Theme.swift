import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        let (r, g, b, a) = Self.parseHex(hex) ?? (0, 0, 0, 1)
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    static func dynamic(light: String, dark: String) -> Color {
        Color(UIColor { trait in
            UIColor(hexString: trait.userInterfaceStyle == .dark ? dark : light) ?? .label
        })
    }

    static func parseHex(_ hex: String) -> (CGFloat, CGFloat, CGFloat, CGFloat)? {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        if s.count == 6 {
            return (CGFloat((v >> 16) & 0xFF) / 255, CGFloat((v >> 8) & 0xFF) / 255, CGFloat(v & 0xFF) / 255, 1)
        }
        return (CGFloat((v >> 24) & 0xFF) / 255, CGFloat((v >> 16) & 0xFF) / 255, CGFloat((v >> 8) & 0xFF) / 255, CGFloat(v & 0xFF) / 255)
    }
}

extension UIColor {
    convenience init?(hexString: String) {
        guard let (r, g, b, a) = Color.parseHex(hexString) else { return nil }
        self.init(red: r, green: g, blue: b, alpha: a)
    }
}

/// Design tokens sampled from cardart.cc and tuned for WCAG contrast (Gallery Light / Night Gallery).
enum Theme {
    static let bgBase = Color.dynamic(light: "#F7FAFD", dark: "#0E1116")
    static let bgStage = Color.dynamic(light: "#EFF3F7", dark: "#151920")
    static let surface = Color.dynamic(light: "#FFFFFF", dark: "#181C23")
    static let surfaceElevated = Color.dynamic(light: "#FFFFFF", dark: "#21262E")
    static let surfaceMuted = Color.dynamic(light: "#EBF0F5", dark: "#222730")
    static let separator = Color.dynamic(light: "#E2E8EE", dark: "#2C323B")
    static let textPrimary = Color.dynamic(light: "#0E151B", dark: "#F2F5F7")
    static let textSecondary = Color.dynamic(light: "#52606D", dark: "#A3ADB8")
    static let textTertiary = Color.dynamic(light: "#667482", dark: "#7C8894")
    static let accent = Color.dynamic(light: "#175E83", dark: "#6FB7DA")
    static let accentFill = Color.dynamic(light: "#175E83", dark: "#63B1D6")
    static let onAccentFill = Color.dynamic(light: "#FFFFFF", dark: "#07171F")
    static let accentSoft = Color.dynamic(light: "#E2EEF5", dark: "#143240")
    static let danger = Color.dynamic(light: "#B42318", dark: "#F97066")

    static let cardRing = Color.dynamic(light: "#00000012", dark: "#FFFFFF1C")
    static let cardRingStrong = Color.dynamic(light: "#00000021", dark: "#FFFFFF2E")
    static let gridShadow = Color.dynamic(light: "#0E151B16", dark: "#0000008C")
    static let panelShadow = Color.dynamic(light: "#0E151B0B", dark: "#00000000")

    static let immersiveBackground = Color(hex: "#0A0B0D")
    static let originalCanvas = Color(hex: "#1A1D21")
    static let walletBackground = Color.dynamic(light: "#F2F2F7", dark: "#0B0D10")

    // Dark-stage chrome overlay tokens (immersive / wander / original)
    static let darkChromeFill = Color.white.opacity(0.14)
    static let darkChromeBorder = Color.white.opacity(0.18)
    static let darkChromeMuted = Color.white.opacity(0.72)
    static let darkChromeHint = Color.white.opacity(0.50)

    static let pageMargin: CGFloat = 16
    static let editorialMargin: CGFloat = 24
    static let gridGap: CGFloat = 12
    static let gridRowGap: CGFloat = 20
    static let cardCornerSmall: CGFloat = 9
    static let cardCornerDetail: CGFloat = 16

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let page: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 26
        static let bottomScrollPad: CGFloat = 32
    }

    enum Radius {
        static let badge: CGFloat = 6
        static let cardSmall: CGFloat = 9
        static let control: CGFloat = 12
        static let panel: CGFloat = 14
        static let tile: CGFloat = 16
        static let cta: CGFloat = 15
    }
}

/// Normalized ambient color derived from a card's dominantColor (design-plan §3.3).
enum AmbientTint {
    static let neutral = Color.dynamic(light: "#64748B", dark: "#93A0AE")

    static func color(for hex: String?) -> Color {
        guard let hex, let (r, g, b, _) = Color.parseHex(hex) else {
            return neutral
        }
        var h: CGFloat = 0, s: CGFloat = 0, brightness: CGFloat = 0, a: CGFloat = 0
        UIColor(red: r, green: g, blue: b, alpha: 1).getHue(&h, saturation: &s, brightness: &brightness, alpha: &a)
        // Preserve delicate pastel hues (e.g. #D6D3F2 Prism Frost, #E2F0F6 Shippō Pearl)
        // while keeping true black/white/grey cards neutral.
        if s < 0.08 || brightness < 0.12 {
            return neutral
        }
        let ns = min(max(s * 1.25, 0.28), 0.56)
        let nb = min(max(brightness, 0.44), 0.80)
        return Color(hue: Double(h), saturation: Double(ns), brightness: Double(nb))
    }

    /// Appearance-tuned atmospheric tint preserving pale pastel hues on light and dark galleries.
    static func pastelColor(for hex: String?, isDark: Bool) -> Color {
        guard let hex, let (r, g, b, _) = Color.parseHex(hex) else {
            return neutral
        }
        var h: CGFloat = 0, s: CGFloat = 0, brightness: CGFloat = 0, a: CGFloat = 0
        UIColor(red: r, green: g, blue: b, alpha: 1).getHue(&h, saturation: &s, brightness: &brightness, alpha: &a)
        if s < 0.08 || brightness < 0.12 {
            return neutral
        }
        let ns = min(max(s * 1.45, 0.28), isDark ? 0.56 : 0.46)
        let nb = isDark ? min(max(brightness, 0.44), 0.72) : min(max(brightness, 0.62), 0.86)
        return Color(hue: Double(h), saturation: Double(ns), brightness: Double(nb))
    }

    /// Rough perceived luminance check so optical highlights won't blow out light cards.
    static func isDarkCard(_ hex: String?) -> Bool {
        guard let hex, let (r, g, b, _) = Color.parseHex(hex) else { return true }
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return lum < 0.50
    }

    /// Returns `color` with a light/dark dependent opacity (e.g. 14% light, 20% dark).
    static func dynamicAlpha(_ color: Color, light: CGFloat, dark: CGFloat) -> Color {
        Color(UIColor { trait in
            UIColor(color).withAlphaComponent(trait.userInterfaceStyle == .dark ? dark : light)
        })
    }

    static func placeholder(for hex: String?, cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(dynamicAlpha(color(for: hex), light: 0.14, dark: 0.20))
    }

    static func stageGradient(for hex: String?, lightPeak: CGFloat = 0.13, darkPeak: CGFloat = 0.22) -> RadialGradient {
        let tint = color(for: hex)
        return RadialGradient(
            colors: [
                dynamicAlpha(tint, light: lightPeak, dark: darkPeak),
                dynamicAlpha(tint, light: 0.02, dark: 0.04),
                .clear,
            ],
            center: UnitPoint(x: 0.5, y: 0.22),
            startRadius: 10,
            endRadius: 420
        )
    }
}

// MARK: - Shared Card Hairline Rim

/// Crisp architectural hairline edge so pale/white cards hold clean separation over mist
/// backgrounds while dark cards catch a subtle gallery skylight highlight.
struct CardSpecularRim: View {
    let cornerRadius: CGFloat
    let isDark: Bool
    var lineWidth: CGFloat = 0.65

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.085),
                    lineWidth: lineWidth
                )

            if isDark {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(0.20), location: 0.0),
                                .init(color: .clear, location: 0.45),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.5
                    )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Adaptive Liquid Glass Surface (iOS 26+ native, iOS 18 material fallback)

extension View {
    @ViewBuilder
    func appGlassSurface<S: InsettableShape>(in shape: S, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint), in: shape)
            } else {
                self.glassEffect(.regular, in: shape)
            }
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .background(tint ?? .clear, in: shape)
                .overlay(shape.strokeBorder(Theme.cardRingStrong, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.10), radius: 14, x: 0, y: 6)
        }
    }

    @ViewBuilder
    func appDarkGlassSurface<S: InsettableShape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.tint(Color.white.opacity(0.08)), in: shape)
        } else {
            self
                .background(.thinMaterial, in: shape)
                .background(Theme.darkChromeFill, in: shape)
                .overlay(shape.strokeBorder(Theme.darkChromeBorder, lineWidth: 0.5))
        }
    }

    @ViewBuilder
    func appGlassInteractiveSurface<S: InsettableShape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Theme.cardRingStrong, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 4)
        }
    }

    /// Restores iOS 26-style soft progressive blur under the top navigation bar
    /// for scrollable containers on iOS 26/27+, falling back cleanly on earlier OS versions.
    @ViewBuilder
    func softTopNavigationEdge() -> some View {
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }

    /// Soft progressive blur + subtle base-tint veil for custom `safeAreaInset(edge: .top)` headers
    /// on tabs that hide the system navigation bar, keeping titles & chips legible over scrolled cards.
    func softTopHeaderBackdrop() -> some View {
        self.background {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.0),
                                .init(color: .black.opacity(0.90), location: 0.62),
                                .init(color: .black.opacity(0.35), location: 0.86),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                LinearGradient(
                    stops: [
                        .init(color: Theme.bgBase.opacity(0.82), location: 0.0),
                        .init(color: Theme.bgBase.opacity(0.56), location: 0.65),
                        .init(color: Theme.bgBase.opacity(0.16), location: 0.88),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .padding(.bottom, -14)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
    }
}
