import Foundation
import SwiftData

@Model
final class FavoriteCard {
    @Attribute(.unique) var cardID: String
    var addedAt: Date
    var titleSnapshot: String

    init(cardID: String, addedAt: Date = .now, titleSnapshot: String) {
        self.cardID = cardID
        self.addedAt = addedAt
        self.titleSnapshot = titleSnapshot
    }
}

@Model
final class CardAlbum {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    @Relationship(deleteRule: .cascade, inverse: \AlbumItem.album)
    var items: [AlbumItem]

    init(id: UUID = UUID(), name: String, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.items = []
    }
}

@Model
final class AlbumItem {
    var cardID: String
    var addedAt: Date
    var titleSnapshot: String
    var album: CardAlbum?

    init(cardID: String, addedAt: Date = .now, titleSnapshot: String) {
        self.cardID = cardID
        self.addedAt = addedAt
        self.titleSnapshot = titleSnapshot
    }
}

@Model
final class ViewHistory {
    @Attribute(.unique) var cardID: String
    var viewedAt: Date
    var titleSnapshot: String

    init(cardID: String, viewedAt: Date = .now, titleSnapshot: String) {
        self.cardID = cardID
        self.viewedAt = viewedAt
        self.titleSnapshot = titleSnapshot
    }
}

enum Persistence {
    static let schema = Schema([FavoriteCard.self, CardAlbum.self, AlbumItem.self, ViewHistory.self])

    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        do {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }
}
