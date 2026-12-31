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
        self.playlistRoute.title
    }

    var subtitle: String? {
        switch self.itemType {
        case let .album(album): album.artistsDisplay.isEmpty ? self.typeLabel : album.artistsDisplay
        case let .playlist(playlist): playlist.author?.name ?? playlist.trackCountDisplay
        }
    }

    var typeLabel: String {
        switch self.itemType {
        case let .album(album): album.trackCount == 1 ? "Single" : String(localized: "Album")
        case .playlist: String(localized: "Playlist")
        }
    }

    var systemImage: String {
        switch self.itemType {
        case let .album(album): album.trackCount == 1 ? "music.note" : "square.stack"
        case .playlist: "music.note.list"
        }
    }

    var playlistRoute: Playlist {
        switch self.itemType {
        case let .album(album):
            Playlist(
                id: album.id,
                title: album.title,
                description: nil,
                thumbnailURL: album.thumbnailURL,
                trackCount: album.trackCount,
                author: album.artists.first ?? Artist.inline(name: album.artistsDisplay, namespace: "album-artist")
            )
        case let .playlist(playlist):
            playlist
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

    static func from(_ detail: PlaylistDetail) -> SidebarPinnedItem? {
        guard !detail.isUploadedSongs else { return nil }
        guard detail.isAlbum else {
            return self.from(Playlist(
                id: detail.id,
                title: detail.title,
                description: detail.description,
                thumbnailURL: detail.thumbnailURL,
                trackCount: detail.trackCount,
                author: detail.author,
                canDelete: detail.canDelete
            ))
        }
        return self.from(Album(
            id: detail.id,
            title: detail.title,
            artists: detail.author.map { [$0] } ?? [],
            thumbnailURL: detail.thumbnailURL,
            year: nil,
            trackCount: detail.resolvedTrackCount
        ))
    }
}
