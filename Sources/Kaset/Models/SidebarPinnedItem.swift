import Foundation

struct SidebarPinnedItem: Identifiable, Codable, Hashable {
    let itemType: ItemType

    enum ItemType: Codable, Hashable {
        case album(Album)
        case playlist(Playlist)
    }

    var id: String {
        self.contentId
    }

    var contentId: String {
        switch self.itemType {
        case let .album(album): album.id
        case let .playlist(playlist): playlist.id
        }
    }

    var identity: String {
        switch self.itemType {
        case let .album(album): "album:\(album.id)"
        case let .playlist(playlist): Self.playlistIdentity(playlist.id)
        }
    }

    var title: String {
        self.collection.title
    }

    var subtitle: String? {
        switch self.itemType {
        case let .album(album): album.artistsDisplay.isEmpty ? self.typeLabel : album.artistsDisplay
        case let .playlist(playlist): playlist.author?.name ?? playlist.trackCountDisplay
        }
    }

    var typeLabel: String {
        switch self.itemType {
        case let .album(album): album.trackCount == 1 ? "Single" : "Album"
        case .playlist: "Playlist"
        }
    }

    var systemImage: String {
        switch self.itemType {
        case let .album(album): album.trackCount == 1 ? "music.note" : "square.stack"
        case .playlist: "music.note.list"
        }
    }

    var collection: TrackCollection {
        switch self.itemType {
        case let .album(album): .album(album)
        case let .playlist(playlist): .playlist(playlist)
        }
    }

    static func playlistIdentity(_ playlistId: String) -> String {
        "playlist:\(LibraryContentIdentity.playlistKey(for: playlistId))"
    }

    static func from(_ album: Album) -> SidebarPinnedItem {
        Self(itemType: .album(album))
    }

    static func from(_ playlist: Playlist) -> SidebarPinnedItem {
        Self(itemType: .playlist(playlist))
    }

    static func from(_ collection: TrackCollection) -> SidebarPinnedItem? {
        switch collection {
        case let .playlist(playlist): self.from(playlist)
        case let .album(album): self.from(album)
        case .uploads: nil
        }
    }
}
