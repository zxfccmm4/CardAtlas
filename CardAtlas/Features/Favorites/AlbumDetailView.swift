import SwiftUI

struct AlbumDetailView: View {
    let albumID: UUID
    var sourceID: String? = nil
    let namespace: Namespace.ID

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var albumTarget: Card?
    @State private var selectMode = false
    @State private var selected: Set<String> = []
    @State private var showRename = false
    @State private var renameText = ""
    @State private var showDeleteConfirm = false

    var body: some View {
        CatalogGate { catalog in
            if let album = app.userData.album(albumID) {
                let items = app.userData.sortedItems(of: album).compactMap { catalog.card($0.cardID) }
                content(catalog: catalog, album: album, cards: items)
            } else {
                EmptyStateView(systemImage: "rectangle.stack.badge.minus", title: String(localized: "album.not_found.title"), message: String(localized: "album.not_found.message")) {
                    EmptyView()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.bgBase.ignoresSafeArea())
            }
        }
        .zoomTransitionDestination(sourceID: sourceID, in: namespace)
    }

    @ViewBuilder
    private func content(catalog: Catalog, album: CardAlbum, cards: [Card]) -> some View {
        let ids = cards.map(\.id)
        Group {
            if cards.isEmpty {
                ScrollView {
                    EmptyStateView(systemImage: "rectangle.stack", title: String(localized: "album.empty.title"), message: String(localized: "album.empty.message")) {
                        Button("nav.go_explore") { app.router.selectedTab = .explore }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 60)
                }
                .softTopNavigationEdge()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        Text(verbatim: String(format: String(localized: "album.count_header_format"), locale: .current, cards.count))
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .padding(.horizontal, 16)
                        CardGridView(
                            cards: cards,
                            catalog: catalog,
                            namespace: namespace,
                            sourcePrefix: "album-\(albumID.uuidString)-",
                            isFavorite: { app.userData.isFavorite($0) },
                            onTap: { card in
                                if selectMode {
                                    toggleSelection(card.id)
                                } else {
                                    app.openCard(card.id, siblings: ids, sourceID: "album-\(albumID.uuidString)-\(card.id)")
                                }
                            },
                            onMenu: { action, card in app.handleMenu(action, card: card) { albumTarget = $0 } },
                            onPrefetch: { _, index in prefetch(cards, around: index) },
                            selectedIDs: selectMode ? selected : nil
                        )
                    }
                    .padding(.bottom, selectMode ? 110 : 36)
                }
                .softTopNavigationEdge()
                .scrollIndicators(.hidden)
            }
        }
        .background(Theme.bgBase.ignoresSafeArea())
        .navigationTitle(album.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        renameText = album.name
                        showRename = true
                    } label: {
                        Label("common.rename", systemImage: "pencil")
                    }
                    if !cards.isEmpty {
                        Button {
                            Haptics.selection()
                            withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                                selectMode.toggle()
                                selected.removeAll()
                            }
                        } label: {
                            Label(selectMode ? "album.select.done" : "album.select.remove_mode", systemImage: "checkmark.circle")
                        }
                    }
                    Divider()
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("album.delete.action", systemImage: "trash")
                    }
                } label: {
                    ToolbarIconLabel(systemImage: "ellipsis")
                }
                .accessibilityLabel("album.actions_a11y")
            }
        }
        .overlay(alignment: .bottom) {
            if selectMode {
                GlassActionBar {
                    HStack {
                        Text(verbatim: String(format: String(localized: "album.selected_count_format"), locale: .current, selected.count))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .padding(.leading, 10)
                        Spacer()
                        Button(role: .destructive) {
                            removeSelected(from: album, catalog: catalog)
                        } label: {
                            Text("album.remove_selected")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.danger)
                        .clipShape(Capsule())
                        .disabled(selected.isEmpty)
                    }
                    .padding(6)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(item: $albumTarget) { card in
            AddToAlbumSheet(card: card)
        }
        .alert("album.rename.title", isPresented: $showRename) {
            TextField("album.name_placeholder", text: $renameText)
            Button("common.save") { app.userData.renameAlbum(album, to: renameText) }
            Button("common.cancel", role: .cancel) {}
        }
        .confirmationDialog("album.delete.confirm_title", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("album.delete.action", role: .destructive) {
                app.userData.deleteAlbum(album)
                Haptics.notify(.warning)
                app.showToast(
                    String(format: String(localized: "toast.album_deleted_format"), locale: .current, album.name),
                    symbol: "trash",
                    isDestructive: true
                )
                app.router.popLast()
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("album.delete.message")
        }
    }

    private func toggleSelection(_ id: String) {
        withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
            if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
        }
        Haptics.selection()
    }

    private func removeSelected(from album: CardAlbum, catalog: Catalog) {
        let count = selected.count
        for id in selected {
            let title = catalog.card(id).map { catalog.displayTitle(for: $0) } ?? ""
            app.userData.setCard(id, title: title, in: album, included: false)
        }
        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
            selected.removeAll()
            selectMode = false
        }
        Haptics.impact(.medium, intensity: 0.8)
        app.showToast(String(format: String(localized: "toast.album_removed_count_format"), locale: .current, count), symbol: "minus.circle")
    }

    private func prefetch(_ cards: [Card], around index: Int) {
        guard index + 1 < cards.count else { return }
        let end = min(index + 9, cards.count)
        let keys = cards[(index + 1)..<end].map { ImageKey(card: $0, variant: .w640) }
        Task { await ImagePipeline.shared.prefetch(keys) }
    }
}
