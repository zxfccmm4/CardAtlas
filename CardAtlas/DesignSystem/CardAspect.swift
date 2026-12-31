import SwiftUI

/// Card geometry rules: 1536:969 aspect, container-width based column count, variant selection.
enum CardAspect {
    static let ratio: CGFloat = 1536.0 / 969.0

    struct Metrics: Equatable {
        let columns: Int
        let margin: CGFloat
        let gap: CGFloat
        let rowGap: CGFloat
        let cardWidth: CGFloat
    }

    /// Column formula from docs/design-plan.md §3.5 (container width, not device model).
    static func metrics(for width: CGFloat, accessibilitySize: Bool = false) -> Metrics {
        let w = max(width, 1)
        let margin: CGFloat = w < 600 ? 16 : (w < 900 ? 20 : 24)
        let gap: CGFloat = w < 900 ? 12 : 16
        let rowGap: CGFloat = w < 900 ? 20 : 24
        if accessibilitySize {
            let cardW = max(120, w - 2 * margin)
            return Metrics(columns: 1, margin: margin, gap: gap, rowGap: rowGap, cardWidth: cardW)
        }
        let columns = max(2, Int(floor((w - 2 * margin + gap) / (156 + gap))))
        let cardW = (w - 2 * margin - CGFloat(columns - 1) * gap) / CGFloat(columns)
        return Metrics(columns: columns, margin: margin, gap: gap, rowGap: rowGap, cardWidth: cardW)
    }

    /// Picks the smallest variant that covers `pixelWidth` displayed pixels.
    static func variant(forPixelWidth pixels: CGFloat) -> ImageVariant {
        if pixels <= 360 { return .w480 }
        if pixels <= 680 { return .w640 }
        if pixels <= 1100 { return .w1024 }
        return .w1536
    }

    /// Corner radius for the detail stage card: clamp(cardWidth * 0.045, 12, 22).
    static func detailCorner(for cardWidth: CGFloat) -> CGFloat {
        min(max(cardWidth * 0.045, 12), 22)
    }
}
