import Foundation

enum ContextMenuItem {
    case song(Song)
    case album(Album)
    case audiobook(Album)
    case playlist(Playlist)
    case artist(Artist)
    case podcastShow(PodcastShow)
    case episode(PodcastEpisode)

    init?(_ item: HomeSectionItem) {
        switch item {
        case let .song(song): self = .song(song)
        case let .album(album): self = .album(album)
        case let .playlist(playlist): self = .playlist(playlist)
        case let .artist(artist): self = .artist(artist)
        case .link: return nil
        }
    }

    init(_ item: SearchResultItem) {
        switch item {
        case let .song(song), let .video(song): self = .song(song)
        case let .album(album): self = .album(album)
        case let .audiobook(album): self = .audiobook(album)
        case let .playlist(playlist): self = .playlist(playlist)
        case let .artist(artist), let .profile(artist): self = .artist(artist)
        case let .podcastShow(show): self = .podcastShow(show)
        case let .podcastEpisode(episode): self = .episode(episode)
        }
    }

    init(_ item: FavoriteItem) {
        switch item.itemType {
        case let .song(song): self = .song(song)
        case let .album(album): self = .album(album)
        case let .playlist(playlist): self = .playlist(playlist)
        case let .artist(artist): self = .artist(artist)
        case let .podcastShow(show): self = .podcastShow(show)
        }
    }

    var shareURL: URL? {
        switch self {
        case let .song(song): song.shareURL
        case let .album(album), let .audiobook(album): album.shareURL
        case let .playlist(playlist): playlist.shareURL
        case let .artist(artist): artist.shareURL
        case let .podcastShow(show): show.shareURL
        case let .episode(episode): episode.playbackSong.shareURL
        }
    }

    var favorite: FavoriteItem? {
        switch self {
        case let .song(song): .from(song)
        case let .album(album), let .audiobook(album): .from(album)
        case let .playlist(playlist): .from(playlist)
        case let .artist(artist): .from(artist)
        case let .podcastShow(show): .from(show)
        case .episode: nil
        }
    }
}
