import Foundation
import Observation
import SwiftData

/// Local user data: favorites, albums and view history (SwiftData, main actor only).
@MainActor
@Observable
final class UserDataStore {
    private let container: ModelContainer
    private let context: ModelContext

    private(set) var favorites: [FavoriteCard] = []
    private(set) var favoriteIDs: Set<String> = []
    private(set) var albums: [CardAlbum] = []
    private(set) var history: [ViewHistory] = []
    private(set) var lastError: String?

    static let historyLimit = 200

    init(inMemory: Bool = false) {
        let container = Persistence.makeContainer(inMemory: inMemory)
        self.container = container
        self.context = container.mainContext
        self.context.autosaveEnabled = true
        refreshAll()
    }

    // MARK: Refresh

    func refreshAll() {
        refreshFavorites()
        refreshAlbums()
        refreshHistory()
    }

    private func refreshFavorites() {
        let d = FetchDescriptor<FavoriteCard>(sortBy: [SortDescriptor(\.addedAt, order: .reverse)])
        favorites = (try? context.fetch(d)) ?? []
        favoriteIDs = Set(favorites.map(\.cardID))
    }

    private func refreshAlbums() {
        let d = FetchDescriptor<CardAlbum>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        albums = (try? context.fetch(d)) ?? []
    }

    private func refreshHistory() {
        var d = FetchDescriptor<ViewHistory>(sortBy: [SortDescriptor(\.viewedAt, order: .reverse)])
        d.fetchLimit = Self.historyLimit
        history = (try? context.fetch(d)) ?? []
    }

    private func save() {
        do {
            try context.save()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Favorites

    func isFavorite(_ cardID: String) -> Bool { favoriteIDs.contains(cardID) }

    /// Returns the new favorite state.
    @discardableResult
    func toggleFavorite(cardID: String, title: String) -> Bool {
        if let existing = favorites.first(where: { $0.cardID == cardID }) {
            context.delete(existing)
            save()
            refreshFavorites()
            return false
        }
        context.insert(FavoriteCard(cardID: cardID, titleSnapshot: title))
        save()
        refreshFavorites()
        return true
    }

    func removeFavorite(cardID: String) {
        guard let existing = favorites.first(where: { $0.cardID == cardID }) else { return }
        context.delete(existing)
        save()
        refreshFavorites()
    }

    // MARK: Albums

    @discardableResult
    func createAlbum(name: String, id: UUID = UUID()) -> CardAlbum? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let album = CardAlbum(id: id, name: trimmed)
        context.insert(album)
        save()
        refreshAlbums()
        return album
    }

    func deleteAlbum(_ album: CardAlbum) {
        context.delete(album)
        save()
        refreshAlbums()
    }

    func renameAlbum(_ album: CardAlbum, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        album.name = trimmed
        album.updatedAt = .now
        save()
        refreshAlbums()
    }

    func album(_ id: UUID) -> CardAlbum? {
        albums.first { $0.id == id }
    }

    func sortedItems(of album: CardAlbum) -> [AlbumItem] {
        album.items.sorted { $0.addedAt > $1.addedAt }
    }

    func isInAlbum(_ album: CardAlbum, cardID: String) -> Bool {
        album.items.contains { $0.cardID == cardID }
    }

    func albumsContaining(cardID: String) -> [CardAlbum] {
        albums.filter { album in album.items.contains { $0.cardID == cardID } }
    }

    func setCard(_ cardID: String, title: String, in album: CardAlbum, included: Bool) {
        if included {
            if !album.items.contains(where: { $0.cardID == cardID }) {
                let item = AlbumItem(cardID: cardID, titleSnapshot: title)
                context.insert(item)
                item.album = album
                album.updatedAt = .now
            }
        } else if let item = album.items.first(where: { $0.cardID == cardID }) {
            context.delete(item)
            album.updatedAt = .now
        }
        save()
        refreshAlbums()
    }

    // MARK: History

    func recordView(cardID: String, title: String) {
        if let existing = history.first(where: { $0.cardID == cardID }) {
            existing.viewedAt = .now
            existing.titleSnapshot = title
        } else {
            context.insert(ViewHistory(cardID: cardID, titleSnapshot: title))
        }
        save()
        let d = FetchDescriptor<ViewHistory>(sortBy: [SortDescriptor(\.viewedAt, order: .reverse)])
        if let all = try? context.fetch(d) {
            if all.count > Self.historyLimit {
                for old in all.dropFirst(Self.historyLimit) { context.delete(old) }
                save()
            }
            history = Array(all.prefix(Self.historyLimit))
        }
    }

    func clearHistory() {
        for item in history { context.delete(item) }
        save()
        refreshHistory()
    }

    func clearAllUserData() {
        for item in favorites { context.delete(item) }
        for album in albums { context.delete(album) }
        for item in history { context.delete(item) }
        save()
        refreshAll()
    }
}
