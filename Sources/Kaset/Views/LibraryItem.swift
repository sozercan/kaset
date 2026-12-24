import Foundation

enum LibraryItem: Identifiable {
    case playlist(Playlist)
    case album(Album)
    case uploadedSongs(UploadedSongs)
    case artist(Artist)
    case podcast(PodcastShow)

    var id: String {
        switch self {
        case let .playlist(playlist): "playlist-\(playlist.id)"
        case let .album(album): "album-\(album.id)"
        case .uploadedSongs: "uploads"
        case let .artist(artist): "artist-\(artist.id)"
        case let .podcast(show): "podcast-\(show.id)"
        }
    }

    var title: String {
        switch self {
        case let .playlist(playlist): playlist.displayTitle
        case let .uploadedSongs(uploads): uploads.title
        case let .album(album): album.displayTitle
        case let .artist(artist): artist.name
        case let .podcast(show): show.title
        }
    }

    var subtitle: String? {
        switch self {
        case let .playlist(playlist):
            playlist.trackCount.map { String(localized: "\($0) songs", comment: "Playlist track count") }
        case let .uploadedSongs(uploads):
            uploads.trackCount.map { String(localized: "\($0) songs", comment: "Uploaded songs count") }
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
        case let .playlist(playlist): playlist.thumbnailURL?.highQualityThumbnailURL
        case let .uploadedSongs(uploads): uploads.thumbnailURL?.highQualityThumbnailURL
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

    var destination: MusicDestination {
        switch self {
        case let .playlist(playlist): .playlist(playlist)
        case let .uploadedSongs(uploads): .collection(.uploads(uploads))
        case let .album(album): .album(album)
        case let .artist(artist): .artist(artist)
        case let .podcast(show): .podcast(show)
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
