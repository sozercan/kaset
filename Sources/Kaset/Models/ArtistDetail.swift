import Foundation

struct ArtistDetailSection: Identifiable, Hashable {
    enum Content: Hashable {
        case albums([Album])
        case playlists([Playlist])
        case artists([Artist])
        case episodes([ArtistEpisode])
        case podcasts([PodcastShow])
    }

    let title: String
    let content: Content
    var more: MusicDestination?

    var id: String {
        let (kind, firstID) = switch self.content {
        case let .albums(albums): ("albums", albums.first?.id.rawValue)
        case let .playlists(playlists): ("playlists", playlists.first?.id.rawValue)
        case let .artists(artists): ("artists", artists.first?.id.rawValue)
        case let .episodes(episodes): ("episodes", episodes.first?.id)
        case let .podcasts(shows): ("podcasts", shows.first?.id)
        }
        return "\(kind):\(self.title):\(firstID ?? "empty")"
    }
}

struct ArtistDetail {
    var artist: Artist
    let description: String?
    var songs: [Song]
    let songsSectionTitle: String?
    let sections: [ArtistDetailSection]
    var thumbnailURL: URL?
    let channelId: ChannelID?
    var isSubscribed: Bool
    let subscriberCount: String?
    let subscribedButtonText: String?
    let unsubscribedButtonText: String?
    let monthlyAudience: String?
    let hasMoreSongs: Bool
    let songsBrowseId: String?
    let songsParams: String?
    let mixPlaylistId: PlaylistID?
    let mixVideoId: String?

    var id: ChannelID {
        self.artist.id
    }

    var name: String {
        self.artist.name
    }

    var profileKind: ArtistProfileKind {
        self.artist.profileKind
    }

    init(
        artist: Artist,
        description: String?,
        songs: [Song],
        songsSectionTitle: String? = nil,
        sections: [ArtistDetailSection] = [],
        thumbnailURL: URL?,
        channelId: ChannelID? = nil,
        isSubscribed: Bool = false,
        subscriberCount: String? = nil,
        subscribedButtonText: String? = nil,
        unsubscribedButtonText: String? = nil,
        monthlyAudience: String? = nil,
        hasMoreSongs: Bool = false,
        songsBrowseId: String? = nil,
        songsParams: String? = nil,
        mixPlaylistId: PlaylistID? = nil,
        mixVideoId: String? = nil
    ) {
        self.artist = artist
        self.description = description
        self.songs = songs
        self.songsSectionTitle = songsSectionTitle
        self.sections = sections
        self.thumbnailURL = thumbnailURL
        self.channelId = channelId
        self.isSubscribed = isSubscribed
        self.subscriberCount = subscriberCount
        self.subscribedButtonText = subscribedButtonText
        self.unsubscribedButtonText = unsubscribedButtonText
        self.monthlyAudience = monthlyAudience
        self.hasMoreSongs = hasMoreSongs
        self.songsBrowseId = songsBrowseId
        self.songsParams = songsParams
        self.mixPlaylistId = mixPlaylistId
        self.mixVideoId = mixVideoId
    }
}
