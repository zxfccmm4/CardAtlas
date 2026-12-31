import SwiftUI

struct FavoritesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.cardNamespace) private var namespace
    @Namespace private var fallbackNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    enum Segment: String, CaseIterable {
        case favorites
        case albums
        case history

        var title: String {
            switch self {
            case .favorites: String(localized: "favorites.segment.favorites")
            case .albums: String(localized: "favorites.segment.albums")
            case .history: String(localized: "favorites.segment.history")
            }
        }
    }

    @State private var segment: Segment = .favorites
    @State private var albumTarget: Card?
    @State private var showNewAlbum = false
    @State private var newAlbumName = ""
    @State private var albumToRename: CardAlbum?
    @State private var renameText = ""
    @State private var albumToDelete: CardAlbum?
    @State private var width: CGFloat = 393

    var body: some View {
        CatalogGate { catalog in
            VStack(spacing: 0) {
                Picker("discover.section.categories", selection: Binding(
                    get: { segment },
                    set: { new in
                        Haptics.selection()
                        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                            segment = new
                        }
                    }
                )) {
                    ForEach(Segment.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)

                ZStack {
                    switch segment {
                    case .favorites:
                        favoritesContent(catalog)
                            .transition(.opacity)
                    case .albums:
                        albumsContent(catalog)
                            .transition(.opacity)
                    case .history:
                        historyContent(catalog)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Theme.bgBase.ignoresSafeArea())
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                if abs(newWidth - width) > 2 { width = newWidth }
            }
            .onAppear {
                if let raw = app.router.favoritesSegment {
                    app.router.favoritesSegment = nil
                    switch raw {
                    case "albums": segment = .albums
                    case "history": segment = .history
                    default: segment = .favorites
                    }
                }
            }
            .navigationTitle("tab.favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.selection()
                        newAlbumName = ""
                        showNewAlbum = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("album.new.title")
                }
            }
            .sheet(item: $albumTarget) { card in
                AddToAlbumSheet(card: card)
            }
            .alert("album.new.title", isPresented: $showNewAlbum) {
                TextField("album.name_placeholder", text: $newAlbumName)
                Button("common.create") {
                    if let album = app.userData.createAlbum(name: newAlbumName) {
                        Haptics.notify(.success)
                        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                            segment = .albums
                        }
                        app.showToast(
                            String(format: String(localized: "toast.album_created_format"), locale: .current, album.name),
                            symbol: "rectangle.stack.badge.plus"
                        )
                    }
                }
                Button("common.cancel", role: .cancel) {}
            } message: {
                Text("album.new.message")
            }
            .alert("album.rename.title", isPresented: Binding(get: { albumToRename != nil }, set: { if !$0 { albumToRename = nil } })) {
                TextField("album.name_placeholder", text: $renameText)
                Button("common.save") {
                    if let album = albumToRename { app.userData.renameAlbum(album, to: renameText) }
                    albumToRename = nil
                }
                Button("common.cancel", role: .cancel) { albumToRename = nil }
            }
            .confirmationDialog("album.delete.confirm_title", isPresented: Binding(get: { albumToDelete != nil }, set: { if !$0 { albumToDelete = nil } }), titleVisibility: .visible) {
                Button("album.delete.action", role: .destructive) {
                    if let album = albumToDelete {
                        app.userData.deleteAlbum(album)
                        Haptics.notify(.warning)
                        app.showToast(
                            String(format: String(localized: "toast.album_deleted_format"), locale: .current, album.name),
                            symbol: "trash",
                            isDestructive: true
                        )
                    }
                    albumToDelete = nil
                }
                Button("common.cancel", role: .cancel) { albumToDelete = nil }
            } message: {
                Text("album.delete.message")
            }
        }
    }

    // MARK: Favorites

    @ViewBuilder
    private func favoritesContent(_ catalog: Catalog) -> some View {
        let cards = app.userData.favorites.compactMap { catalog.card($0.cardID) }
        if cards.isEmpty {
            ScrollView {
                EmptyStateView(systemImage: "heart", title: String(localized: "favorites.empty.title"), message: String(localized: "favorites.empty.message")) {
                    HStack(spacing: 10) {
                        Button("nav.go_discover") { app.router.selectedTab = .discover }
                            .buttonStyle(.borderedProminent)
                        Button("nav.go_explore") { app.router.selectedTab = .explore }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 60)
            }
            .softTopNavigationEdge()
        } else {
            let ids = cards.map(\.id)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: String(format: String(localized: "favorites.count_header_format"), locale: .current, cards.count))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .padding(.horizontal, 16)
                    CardGridView(
                        cards: cards,
                        catalog: catalog,
                        namespace: namespace ?? fallbackNamespace,
                        sourcePrefix: "fav-",
                        isFavorite: { app.userData.isFavorite($0) },
                        onTap: { card in app.openCard(card.id, siblings: ids, sourceID: "fav-\(card.id)") },
                        onMenu: { action, card in app.handleMenu(action, card: card) { albumTarget = $0 } },
                        onPrefetch: { _, index in prefetch(cards, around: index) }
                    )
                }
                .padding(.bottom, 36)
            }
            .softTopNavigationEdge()
            .scrollIndicators(.hidden)
        }
    }

    // MARK: Albums (adaptive grid columns)

    @ViewBuilder
    private func albumsContent(_ catalog: Catalog) -> some View {
        let albums = app.userData.albums
        if albums.isEmpty {
            ScrollView {
                EmptyStateView(systemImage: "rectangle.stack", title: String(localized: "albums.empty.title"), message: String(localized: "albums.empty.message")) {
                    Button("album.new.title") {
                        newAlbumName = ""
                        showNewAlbum = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 60)
            }
            .softTopNavigationEdge()
        } else {
            let metrics = CardAspect.metrics(for: width, accessibilitySize: dynamicTypeSize.isAccessibilitySize)
            let columns = Array(repeating: GridItem(.flexible(), spacing: metrics.gap, alignment: .top), count: metrics.columns)
            ScrollView {
                LazyVGrid(columns: columns, spacing: metrics.rowGap) {
                    ForEach(albums) { album in
                        let srcID = "album-cover-\(album.id.uuidString)"
                        Button {
                            app.router.push(.album(id: album.id, sourceID: srcID))
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                AlbumCoverView(album: album, catalog: catalog)
                                    .shadow(color: Theme.gridShadow, radius: 6, x: 0, y: 3)
                                Text(album.name)
                                    .font(AppFont.cardTitle)
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Text(verbatim: String(format: String(localized: "album.meta_format"), locale: .current, album.items.count, Formatters.date(album.updatedAt)))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textTertiary)
                                    .monospacedDigit()
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(CardPressButtonStyle())
                        .zoomTransitionSource(id: srcID, in: namespace ?? fallbackNamespace)
                        .contextMenu {
                            Button {
                                renameText = album.name
                                albumToRename = album
                            } label: {
                                Label("common.rename", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                albumToDelete = album
                            } label: {
                                Label("album.delete.action", systemImage: "trash")
                            }
                        }
                        .accessibilityLabel(String(format: String(localized: "album.a11y_format"), locale: .current, album.name, album.items.count))
                    }
                }
                .padding(.horizontal, metrics.margin)
                .padding(.top, 4)
                .padding(.bottom, 36)
            }
            .softTopNavigationEdge()
            .scrollIndicators(.hidden)
        }
    }

    // MARK: History

    @ViewBuilder
    private func historyContent(_ catalog: Catalog) -> some View {
        let rows = app.userData.history.compactMap { item -> (String, Card, Date)? in
            guard let card = catalog.card(item.cardID) else { return nil }
            return (item.cardID, card, item.viewedAt)
        }
        if rows.isEmpty {
            ScrollView {
                EmptyStateView(systemImage: "clock", title: String(localized: "history.empty.title"), message: String(localized: "history.empty.message")) {
                    Button("nav.go_discover") { app.router.selectedTab = .discover }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.top, 60)
            }
            .softTopNavigationEdge()
        } else {
            let ids = rows.map(\.0)
            ScrollView {
                LazyVStack(spacing: 0) {
                    HStack {
                        Text(verbatim: String(format: String(localized: "history.count_header_format"), locale: .current, rows.count))
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                        Spacer()
                        Button("common.clear") {
                            withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                                app.userData.clearHistory()
                            }
                            Haptics.impact(.light, intensity: 0.7)
                            app.showToast(String(localized: "toast.history_cleared"), symbol: "trash")
                        }
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)

                    ForEach(Array(rows.enumerated()), id: \.element.0) { _, row in
                        let srcID = "history-\(row.0)"
                        Button {
                            app.openCard(row.0, siblings: ids, sourceID: srcID)
                        } label: {
                            HStack(spacing: 12) {
                                RemoteCardImage(card: row.1, variant: .w480, cornerRadius: 7)
                                    .frame(width: 78)
                                    .zoomTransitionSource(id: srcID, in: namespace ?? fallbackNamespace)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(catalog.displayTitle(for: row.1))
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text("\(catalog.typeName(row.1.type)) · \(Formatters.date(row.2))")
                                        .font(.footnote)
                                        .foregroundStyle(Theme.textTertiary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(CardPressButtonStyle(pressedScale: 0.985))
                        Divider().padding(.leading, 106)
                    }
                }
                .padding(.bottom, 36)
            }
            .softTopNavigationEdge()
            .scrollIndicators(.hidden)
        }
    }

    private func prefetch(_ cards: [Card], around index: Int) {
        guard index + 1 < cards.count else { return }
        let end = min(index + 9, cards.count)
        let keys = cards[(index + 1)..<end].map { ImageKey(card: $0, variant: .w640) }
        Task { await ImagePipeline.shared.prefetch(keys) }
    }
}

/// 2×2 collage cover for an album (first four cards), same 1536:969 aspect as a card.
struct AlbumCoverView: View {
    let album: CardAlbum
    let catalog: Catalog
    var cornerRadius: CGFloat = 14

    var body: some View {
        let cards = album.items.sorted { $0.addedAt > $1.addedAt }.prefix(4).compactMap { catalog.card($0.cardID) }
        let slots: [Card?] = (0..<4).map { $0 < cards.count ? cards[$0] : nil }
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let cellW = (w - 1.5) / 2
            let cellH = (h - 1.5) / 2
            VStack(spacing: 1.5) {
                HStack(spacing: 1.5) {
                    cell(slots[0], width: cellW, height: cellH)
                    cell(slots[1], width: cellW, height: cellH)
                }
                HStack(spacing: 1.5) {
                    cell(slots[2], width: cellW, height: cellH)
                    cell(slots[3], width: cellW, height: cellH)
                }
            }
            .frame(width: w, height: h)
            .background(Theme.bgBase)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Theme.cardRing, lineWidth: 0.5))
        }
        .aspectRatio(CardAspect.ratio, contentMode: .fit)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func cell(_ card: Card?, width: CGFloat, height: CGFloat) -> some View {
        if let card {
            RemoteCardImage(card: card, variant: .w480, cornerRadius: 0, showsRing: false)
                .frame(width: width, height: height)
                .clipped()
        } else {
            ZStack {
                Theme.surfaceMuted
                Image(systemName: "creditcard")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary.opacity(0.35))
            }
            .frame(width: width, height: height)
        }
    }
}
