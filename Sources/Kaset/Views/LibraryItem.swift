import Foundation

struct LibraryPlaylistRoute: Hashable {
    let playlist: Playlist

    static func == (lhs: Self, rhs: Self) -> Bool {
        LibraryContentIdentity.playlistKey(for: lhs.playlist) == LibraryContentIdentity.playlistKey(for: rhs.playlist)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(LibraryContentIdentity.playlistKey(for: self.playlist))
    }
}

enum LibraryItem: Identifiable {
    case playlist(Playlist)
    case album(Album)
    case uploadedSongs(Playlist)
    case artist(Artist)
    case podcast(PodcastShow)

    var id: String {
        switch self {
        case let .playlist(playlist): "playlist-\(playlist.id)"
        case let .album(album): "album-\(album.id)"
        case let .uploadedSongs(playlist): "uploads-\(playlist.id)"
        case let .artist(artist): "artist-\(artist.id)"
        case let .podcast(show): "podcast-\(show.id)"
        }
    }

    var title: String {
        switch self {
        case let .playlist(playlist), let .uploadedSongs(playlist): playlist.title
        case let .album(album): album.title
        case let .artist(artist): artist.name
        case let .podcast(show): show.title
        }
    }

    var subtitle: String? {
        switch self {
        case let .playlist(playlist):
            playlist.trackCount.map { String(localized: "\($0) songs", comment: "Playlist track count") }
        case let .uploadedSongs(playlist):
            playlist.trackCount.map { String(localized: "\($0) songs", comment: "Uploaded songs count") }
                ?? String(localized: "Uploads")
        case let .album(album):
            Self.albumSubtitle(album)
        case .artist:
            String(localized: "Artist")
        case let .podcast(show):
            show.author
        }
    }

    var thumbnailURL: URL? {
        switch self {
        case let .playlist(playlist), let .uploadedSongs(playlist): playlist.thumbnailURL?.highQualityThumbnailURL
        case let .album(album): album.thumbnailURL?.highQualityThumbnailURL
        case let .artist(artist): artist.thumbnailURL?.highQualityThumbnailURL
        case let .podcast(show): show.thumbnailURL
        }
    }

    var placeholderIcon: String {
        switch self {
        case .playlist: "music.note.list"
        case .album: "square.stack"
        case .uploadedSongs: "tray.and.arrow.up.fill"
        case .artist: "person.fill"
        case .podcast: "mic.fill"
        }
    }

    var navigationValue: any Hashable {
        switch self {
        case let .playlist(playlist): LibraryPlaylistRoute(playlist: playlist)
        case let .uploadedSongs(playlist): playlist
        case let .album(album): album.detailPlaylist()
        case let .artist(artist): artist
        case let .podcast(show): show
        }
    }

    var menuItem: ContextMenuItem? {
        switch self {
        case let .playlist(playlist): .playlist(playlist)
        case let .album(album): .album(album)
        case .uploadedSongs: nil
        case let .artist(artist): .artist(artist)
        case let .podcast(show): .podcastShow(show)
        }
    }

    private static func albumSubtitle(_ album: Album) -> String {
        let metadata = [album.artistsDisplay.isEmpty ? nil : album.artistsDisplay, album.year].compactMap(\.self)
        return metadata.isEmpty ? String(localized: "Album") : metadata.joined(separator: " • ")
    }
}
