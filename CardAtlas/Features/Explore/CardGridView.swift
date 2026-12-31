import SwiftUI

enum CardMenuAction {
    case toggleFavorite
    case addToAlbum
    case copyTitle
}

/// Grid of card tiles: columns derived from container width (see CardAspect.metrics).
/// Uses tactile Button styles, scoped zoom-transition sources, pointer hover, and prefetch.
struct CardGridView: View {
    let cards: [Card]
    let catalog: Catalog
    let namespace: Namespace.ID
    var sourcePrefix: String = ""
    var isFavorite: (String) -> Bool = { _ in false }
    var onTap: (Card) -> Void
    var onMenu: ((CardMenuAction, Card) -> Void)? = nil
    var onPrefetch: ((Card, Int) -> Void)? = nil
    var showsContextMenu: Bool = true
    var selectedIDs: Set<String>? = nil
    var horizontalMargin: CGFloat? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0

    var body: some View {
        let baseMetrics = CardAspect.metrics(for: width > 0 ? width : 393, accessibilitySize: dynamicTypeSize.isAccessibilitySize)
        let effectiveMargin = horizontalMargin ?? baseMetrics.margin
        let effectiveCardWidth: CGFloat = {
            guard let horizontalMargin else { return baseMetrics.cardWidth }
            let w = width > 0 ? width : 393
            return max(110, (w - 2 * horizontalMargin - CGFloat(baseMetrics.columns - 1) * baseMetrics.gap) / CGFloat(baseMetrics.columns))
        }()
        let columns = Array(repeating: GridItem(.flexible(), spacing: baseMetrics.gap, alignment: .top), count: baseMetrics.columns)
        LazyVGrid(columns: columns, alignment: .leading, spacing: baseMetrics.rowGap) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                let srcID = "\(sourcePrefix)\(card.id)"
                Button {
                    if selectedIDs == nil { Haptics.impact(.light, intensity: 0.45) }
                    onTap(card)
                } label: {
                    CardTileView(
                        card: card,
                        catalog: catalog,
                        cardWidth: effectiveCardWidth,
                        lineLimit: dynamicTypeSize.isAccessibilitySize ? 2 : 1
                    )
                        .overlay(alignment: .topTrailing) {
                            if let selectedIDs {
                                let isSelected = selectedIDs.contains(card.id)
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? Theme.accent : Theme.surface)
                                    .shadow(color: .black.opacity(0.32), radius: 3, x: 0, y: 1)
                                    .padding(6)
                                    .symbolEffect(.bounce, value: isSelected)
                                    .accessibilityHidden(true)
                            }
                        }
                }
                .buttonStyle(CardPressButtonStyle())
                .zoomTransitionSource(id: srcID, in: namespace)
                .onAppear { onPrefetch?(card, index) }
                .contextMenu {
                    if showsContextMenu, let onMenu {
                        let fav = isFavorite(card.id)
                        Button {
                            onMenu(.toggleFavorite, card)
                        } label: {
                            Label(fav ? "card.action.unfavorite" : "card.action.favorite", systemImage: fav ? "heart.slash" : "heart")
                        }
                        Button {
                            onMenu(.addToAlbum, card)
                        } label: {
                            Label("card.action.add_to_album_ellipsis", systemImage: "rectangle.stack.badge.plus")
                        }
                        Divider()
                        Button {
                            onMenu(.copyTitle, card)
                        } label: {
                            Label("card.action.copy_title", systemImage: "doc.on.doc")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, effectiveMargin)
        .animation(AppMotion.resolve(.easeOut(duration: 0.22), reduceMotion: reduceMotion), value: baseMetrics.columns)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
            if abs(newWidth - width) > 2 { width = newWidth }
        }
    }
}

struct CardTileView: View {
    let card: Card
    let catalog: Catalog
    let cardWidth: CGFloat
    var lineLimit: Int = 1
    var showsMeta: Bool = true

    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme

    private var variant: ImageVariant {
        CardAspect.variant(forPixelWidth: cardWidth * displayScale)
    }

    private var metaText: String {
        if let issuer = catalog.issuerDisplayName(for: card) { return issuer }
        return catalog.compactTypeName(card.type)
    }

    private var accessibilityLabel: String {
        var parts: [String] = [catalog.displayTitle(for: card)]
        if let issuer = catalog.issuerDisplayName(for: card) { parts.append(issuer) }
        parts.append(catalog.typeName(card.type))
        if card.featured { parts.append(String(localized: "badge.featured")) }
        if card.likeCount > 0 { parts.append(String(format: String(localized: "card.likes_a11y_format"), locale: .current, card.likeCount)) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RemoteCardImage(card: card, variant: variant, cornerRadius: Theme.cardCornerSmall)
                .overlay {
                    CardSpecularRim(cornerRadius: Theme.cardCornerSmall, isDark: colorScheme == .dark, lineWidth: 0.5)
                }
                .shadow(color: Theme.gridShadow, radius: 5, x: 0, y: 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if card.featured {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    Text(catalog.displayTitle(for: card))
                        .font(AppFont.cardTitle)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(lineLimit)
                        .multilineTextAlignment(.leading)
                }
                if showsMeta {
                    HStack(spacing: 4) {
                        Text(metaText)
                            .font(AppFont.meta)
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if card.likeCount > 0 {
                            Image(systemName: "heart")
                                .font(.caption2)
                                .foregroundStyle(Theme.textTertiary)
                            Text(Formatters.compact(card.likeCount))
                                .font(AppFont.meta)
                                .foregroundStyle(Theme.textTertiary)
                                .monospacedDigit()
                        } else if card.source == .cardentify {
                            Text(verbatim: card.localizedSubtype ?? "Cardentify")
                                .font(AppFont.meta)
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("card.tile.a11y_hint")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("cardTile")
    }
}
