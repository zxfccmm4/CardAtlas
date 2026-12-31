import SwiftUI

struct AddToAlbumSheet: View {
    let card: Card

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                if app.userData.albums.isEmpty {
                    Section {
                        Text("album.sheet.empty_hint")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                } else {
                    Section("album.sheet.select_section") {
                        ForEach(app.userData.albums) { album in
                            let included = app.userData.isInAlbum(album, cardID: card.id)
                            Button {
                                toggle(album)
                            } label: {
                                HStack(spacing: 12) {
                                    if let catalog = app.catalogStore.catalog {
                                        AlbumCoverView(album: album, catalog: catalog, cornerRadius: 6)
                                            .frame(width: 48)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(album.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Text(verbatim: String(format: String(localized: "common.card_count_format"), locale: .current, Formatters.compact(album.items.count)))
                                            .font(.caption)
                                            .foregroundStyle(Theme.textTertiary)
                                            .monospacedDigit()
                                    }
                                    Spacer()
                                    Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(included ? Theme.accent : Theme.textTertiary)
                                        .symbolEffect(.bounce, value: included)
                                }
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section {
                    Button {
                        newName = ""
                        showNew = true
                    } label: {
                        Label("album.new.title", systemImage: "plus.circle")
                    }
                }
            }
            .softTopNavigationEdge()
            .navigationTitle("album.sheet.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton(style: .confirm) {
                        dismiss()
                    }
                }
            }
            .alert("album.new.title", isPresented: $showNew) {
                TextField("album.name_placeholder", text: $newName)
                Button("album.create_and_add") {
                    if let album = app.userData.createAlbum(name: newName) {
                        let title = app.catalogStore.catalog?.displayTitle(for: card) ?? card.title
                        app.userData.setCard(card.id, title: title, in: album, included: true)
                        Haptics.notify(.success)
                        app.showToast(
                            String(format: String(localized: "toast.added_to_album_format"), locale: .current, album.name),
                            symbol: "checkmark.circle.fill"
                        )
                    }
                }
                Button("common.cancel", role: .cancel) {}
            } message: {
                Text("album.sheet.enter_name")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func toggle(_ album: CardAlbum) {
        let inAlbum = app.userData.isInAlbum(album, cardID: card.id)
        let title = app.catalogStore.catalog?.displayTitle(for: card) ?? card.title
        app.userData.setCard(card.id, title: title, in: album, included: !inAlbum)
        Haptics.selection()
        app.showToast(
            String(format: String(localized: inAlbum ? "toast.removed_from_album_format" : "toast.added_to_album_format"), locale: .current, album.name),
            symbol: inAlbum ? "minus.circle" : "checkmark.circle.fill"
        )
    }
}
