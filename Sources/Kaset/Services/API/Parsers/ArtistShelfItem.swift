import Foundation

enum ArtistShelfItem {
    case album(Album)
    case single(Album)
    case playlist(Playlist)
    case artist(Artist)
    case episode(ArtistEpisode)
    case podcast(PodcastShow)

    var kind: ArtistShelfKind {
        switch self {
        case .album: .albums
        case .single: .singles
        case .playlist: .playlistsByArtist
        case .artist: .relatedArtists
        case .episode: .episodes
        case .podcast: .podcasts
        }
    }

    var album: Album? {
        if case let .album(album) = self {
            album
        } else {
            nil
        }
    }

    var single: Album? {
        if case let .single(album) = self {
            album
        } else {
            nil
        }
    }

    var playlist: Playlist? {
        if case let .playlist(playlist) = self {
            playlist
        } else {
            nil
        }
    }

    var artist: Artist? {
        if case let .artist(artist) = self {
            artist
        } else {
            nil
        }
    }

    var episode: ArtistEpisode? {
        if case let .episode(episode) = self {
            episode
        } else {
            nil
        }
    }

    var podcast: PodcastShow? {
        if case let .podcast(show) = self {
            show
        } else {
            nil
        }
    }
}
