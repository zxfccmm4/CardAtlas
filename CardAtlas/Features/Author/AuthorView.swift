import SwiftUI

struct AuthorView: View {
    let authorIndex: Int
    let namespace: Namespace.ID

    @Environment(AppModel.self) private var app
    @State private var albumTarget: Card?

    var body: some View {
        CatalogGate { catalog in
            let cards = catalog.cardIndices(byAuthor: authorIndex).map { catalog.cards[$0] }
            let ids = cards.map(\.id)
            let totalLikes = cards.reduce(0) { $0 + $1.likeCount }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if let author = catalog.author(forIndex: authorIndex) {
                        HStack(spacing: 14) {
                            AvatarView(path: author.image, name: author.name, size: 54)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(author.name)
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Text("@\(author.handle)")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(verbatim: String(format: String(localized: "author.works_count_format"), locale: .current, cards.count))
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .monospacedDigit()
                                if totalLikes > 0 {
                                    Text(verbatim: String(format: String(localized: "author.total_likes_format"), locale: .current, Formatters.compact(totalLikes)))
                                        .font(.caption)
                                        .foregroundStyle(Theme.textTertiary)
                                        .monospacedDigit()
                                }
                            }
                        }
                        .padding(14)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
                        .padding(.horizontal, 16)
                    }
                    CardGridView(
                        cards: cards,
                        catalog: catalog,
                        namespace: namespace,
                        sourcePrefix: "author-\(authorIndex)-",
                        isFavorite: { app.userData.isFavorite($0) },
                        onTap: { card in app.openCard(card.id, siblings: ids, sourceID: "author-\(authorIndex)-\(card.id)") },
                        onMenu: { action, card in app.handleMenu(action, card: card) { albumTarget = $0 } },
                        onPrefetch: { _, index in
                            guard index + 1 < cards.count else { return }
                            let end = min(index + 9, cards.count)
                            let keys = cards[(index + 1)..<end].map { ImageKey(card: $0, variant: .w640) }
                            Task { await ImagePipeline.shared.prefetch(keys) }
                        }
                    )
                }
                .padding(.top, 8)
                .padding(.bottom, 36)
            }
            .softTopNavigationEdge()
            .scrollIndicators(.hidden)
            .background(Theme.bgBase.ignoresSafeArea())
            .navigationTitle(catalog.author(forIndex: authorIndex)?.name ?? String(localized: "author.nav_title_fallback"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .sheet(item: $albumTarget) { card in
                AddToAlbumSheet(card: card)
            }
        }
    }
}
