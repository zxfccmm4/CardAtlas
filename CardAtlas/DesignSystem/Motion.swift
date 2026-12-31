import SwiftUI

/// Unified motion tokens for CardAtlas.
/// Curves are calibrated to feel crisp and physical without distracting from card artwork.
enum AppMotion {
    /// Micro-interactions: presses, chips, toggles, filter badges.
    static let snappy = Animation.spring(duration: 0.26, bounce: 0.16)
    /// Layout changes, mode/segment switches, card swaps, scroll headers.
    static let smooth = Animation.spring(duration: 0.38, bounce: 0.06)
    /// Hero stage transitions: show <-> wallet morph, card stack fan, deck release.
    static let stage = Animation.spring(duration: 0.44, bounce: 0.12)
    /// Staggered welcome card fan-out.
    static let gentle = Animation.spring(duration: 0.62, bounce: 0.16)
    /// Ambient radial tint cross-fade when changing cards.
    static let ambient = Animation.easeInOut(duration: 0.45)
    /// Subtle image decode fade-in.
    static let imageFade = Animation.easeOut(duration: 0.14)

    /// Collapses energetic springs into a brief opacity-friendly curve when Reduce Motion is on.
    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.12) : animation
    }
}

/// Physical press feedback + iPad pointer hover for card tiles, featured banners, and category tiles.
struct CardPressButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.965
    var pressedBrightness: Double = -0.02

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1)
            .brightness(configuration.isPressed ? pressedBrightness : 0)
            .opacity(configuration.isPressed && reduceMotion ? 0.85 : 1)
            .animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion), value: configuration.isPressed)
            .hoverEffect(.highlight)
    }
}

/// Tight tactile scale response for small pills and filter chips.
struct ChipPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.935 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// Gentle press scale for floating glass icon/action buttons.
struct IconPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.90 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

private struct ZoomTransitionSourceModifier: ViewModifier {
    let id: String
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.matchedTransitionSource(id: id, in: namespace)
        } else {
            content
        }
    }
}

private struct ZoomTransitionDestinationModifier: ViewModifier {
    let sourceID: String?
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if let sourceID {
            if #available(iOS 18.0, *) {
                content.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
            } else {
                content
            }
        } else {
            content
        }
    }
}

extension View {
    /// Marks a visual card or thumbnail as the origin for an iOS 18+ zoom transition.
    func zoomTransitionSource(id: String, in namespace: Namespace.ID) -> some View {
        modifier(ZoomTransitionSourceModifier(id: id, namespace: namespace))
    }

    /// Applies an iOS 18+ zoom transition when a matching source ID is available.
    /// Deep links and non-card entries pass `nil` and fall back to the default transition.
    func zoomTransitionDestination(sourceID: String?, in namespace: Namespace.ID) -> some View {
        modifier(ZoomTransitionDestinationModifier(sourceID: sourceID, namespace: namespace))
    }

    /// Applies a semantic zoom transition when a source ID is known.
    func cardZoomTransition(sourceID: String?, in namespace: Namespace.ID) -> some View {
        zoomTransitionDestination(sourceID: sourceID, in: namespace)
    }

    /// Runs `body` inside `withAnimation` using a Reduce-Motion-aware curve.
    @MainActor
    func performAppAnimation(_ animation: Animation, reduceMotion: Bool, _ updates: () -> Void) {
        withAnimation(AppMotion.resolve(animation, reduceMotion: reduceMotion), updates)
    }
}
