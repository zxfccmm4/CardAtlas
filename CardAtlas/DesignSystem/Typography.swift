import SwiftUI

/// Semantic typography tokens backed strictly by Dynamic Type text styles.
enum AppFont {
    static let detailTitle: Font = .title.weight(.bold)
    static let sectionTitle: Font = .title3.weight(.bold)
    static let cardTitle: Font = .subheadline.weight(.semibold)
    static let cardTitleCompact: Font = .footnote.weight(.medium)
    static let body: Font = .body
    static let meta: Font = .footnote
    static let metaMedium: Font = .footnote.weight(.medium)
    static let badge: Font = .caption2.weight(.semibold)
    static let metric: Font = .subheadline.weight(.medium)
    static let cta: Font = .headline
    static let chip: Font = .subheadline.weight(.medium)
    static let badgeCount: Font = .caption2.weight(.bold)
}
