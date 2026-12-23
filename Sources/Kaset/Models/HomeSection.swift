import Foundation

struct HomeSection: Identifiable, Hashable {
    let id: String
    let title: String
    let items: [HomeSectionItem]
    let isChart: Bool

    init(id: String, title: String, items: [HomeSectionItem], isChart: Bool = false) {
        self.id = id
        self.title = title
        self.items = items
        self.isChart = isChart
    }

    var isPageDirectory: Bool {
        self.items.allSatisfy { item in
            guard case let .link(link) = item else { return false }
            return link.endpoint.params == nil
        }
    }
}

enum HomeSectionItem: Identifiable, Hashable {
    case song(Song)
    case album(Album)
    case playlist(Playlist)
    case artist(Artist)
    case link(BrowseLink)

    var id: String {
        switch self {
        case let .song(song):
            "song-\(song.id)"
        case let .album(album):
            "album-\(album.id)"
        case let .playlist(playlist):
            "playlist-\(playlist.id)"
        case let .artist(artist):
            "artist-\(artist.id)"
        case let .link(link):
            "link-\(link.endpoint.browseId)-\(link.endpoint.params ?? "")"
        }
    }

    var title: String {
        switch self {
        case let .song(song):
            song.title
        case let .album(album):
            album.title
        case let .playlist(playlist):
            playlist.title
        case let .artist(artist):
            artist.name
        case let .link(link):
            link.title
        }
    }

    var subtitle: String? {
        switch self {
        case let .song(song):
            song.artistsDisplay
        case let .album(album):
            album.artistsDisplay
        case let .playlist(playlist):
            playlist.author?.name
        case .artist:
            "Artist"
        case .link:
            nil
        }
    }

    var homeCardSubtitle: String? {
        guard let subtitle else { return nil }
        return Self.bulletSeparatedSubtitle(subtitle) ?? Self.viewCountSubtitle(subtitle) ?? Self.reorderedMediaSubtitle(subtitle) ?? subtitle
    }

    private static func bulletSeparatedSubtitle(_ subtitle: String) -> String? {
        guard subtitle.contains(" • ") else { return nil }
        return subtitle.replacingOccurrences(of: " • ", with: " - ")
    }

    private static func viewCountSubtitle(_ subtitle: String) -> String? {
        let components = Self.subtitleComponents(subtitle)
        guard components.count > 1,
              components.last?.lowercased().contains("views") == true
        else {
            return nil
        }

        let name = components.dropLast().joined(separator: ", ")
        return "\(name) - \(components[components.count - 1])"
    }

    private static func reorderedMediaSubtitle(_ subtitle: String) -> String? {
        let components = Self.subtitleComponents(subtitle)

        guard components.count > 1,
              let mediaType = Self.normalizedLeadingMediaType(components[0])
        else {
            return nil
        }

        return "\(components.dropFirst().joined(separator: ", ")) - \(mediaType)"
    }

    private static func subtitleComponents(_ subtitle: String) -> [String] {
        subtitle
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func normalizedLeadingMediaType(_ value: String) -> String? {
        switch value.lowercased() {
        case "album":
            "Album"
        case "song":
            "Song"
        case "single":
            "Single"
        case "ep":
            "EP"
        case "playlist":
            "Playlist"
        case "podcast":
            "Podcast"
        case "episode":
            "Episode"
        case "video":
            "Video"
        default:
            nil
        }
    }

    var thumbnailURL: URL? {
        switch self {
        case let .song(song):
            song.thumbnailURL
        case let .album(album):
            album.thumbnailURL
        case let .playlist(playlist):
            playlist.thumbnailURL
        case let .artist(artist):
            artist.thumbnailURL
        case let .link(link):
            link.thumbnailURL
        }
    }

    var isVideoSong: Bool {
        guard case let .song(song) = self else { return false }
        if let musicVideoType = song.musicVideoType {
            return musicVideoType != .atv
        }
        let subtitle = song.artistsDisplay.lowercased()
        return subtitle.contains("views") || subtitle.contains("video")
    }

    var videoId: String? {
        switch self {
        case let .song(song):
            song.videoId
        default:
            nil
        }
    }

    var browseId: String? {
        switch self {
        case .song:
            nil
        case let .album(album):
            album.id
        case let .playlist(playlist):
            playlist.id
        case let .artist(artist):
            artist.id
        case let .link(link):
            link.endpoint.browseId
        }
    }

    var playlist: Playlist? {
        if case let .playlist(playlist) = self {
            return playlist
        }
        return nil
    }

    var album: Album? {
        if case let .album(album) = self {
            return album
        }
        return nil
    }

    var artist: Artist? {
        if case let .artist(artist) = self {
            return artist
        }
        return nil
    }

    func hasSameCardContent(as other: Self) -> Bool {
        guard self == other else { return false }
        guard case let .song(lhsSong) = self,
              case let .song(rhsSong) = other
        else { return true }

        return lhsSong.id == rhsSong.id
            && lhsSong.title == rhsSong.title
            && lhsSong.artists == rhsSong.artists
            && lhsSong.album == rhsSong.album
            && lhsSong.duration == rhsSong.duration
            && lhsSong.thumbnailURL == rhsSong.thumbnailURL
            && lhsSong.isPlayable == rhsSong.isPlayable
            && lhsSong.videoAvailability == rhsSong.videoAvailability
            && lhsSong.musicVideoType == rhsSong.musicVideoType
            && lhsSong.likeStatus == rhsSong.likeStatus
            && lhsSong.libraryMembership == rhsSong.libraryMembership
            && lhsSong.feedbackTokens == rhsSong.feedbackTokens
            && lhsSong.isExplicit == rhsSong.isExplicit
            && lhsSong.playlistSetVideoId == rhsSong.playlistSetVideoId
            && lhsSong.audioTrackVideoId == rhsSong.audioTrackVideoId
    }
}
