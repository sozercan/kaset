import Foundation

enum BrowseTarget: Hashable {
    case album(AlbumID)
    case playlist(PlaylistID)
    case artist(ChannelID)
    case profile(ChannelID)
    case podcastShow(String)
    case podcastEpisode

    init?(browseId: String, pageType: String? = nil) {
        guard let target = Self.byPageType(pageType, browseId) ?? Self.byPrefix(browseId) else { return nil }
        self = target
    }

    var album: AlbumID? {
        guard case let .album(id) = self else { return nil }
        return id
    }

    var playlist: PlaylistID? {
        guard case let .playlist(id) = self else { return nil }
        return id
    }

    private static func byPageType(_ pageType: String?, _ id: String) -> BrowseTarget? {
        switch pageType {
        case "MUSIC_PAGE_TYPE_ALBUM", "MUSIC_PAGE_TYPE_AUDIOBOOK": .album(AlbumID(id))
        case "MUSIC_PAGE_TYPE_PLAYLIST": .playlist(PlaylistID(id))
        case "MUSIC_PAGE_TYPE_ARTIST", "MUSIC_PAGE_TYPE_LIBRARY_ARTIST": .artist(ChannelID(id))
        case "MUSIC_PAGE_TYPE_USER_CHANNEL": .profile(ChannelID(id))
        case "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE": .podcastShow(id)
        default: nil
        }
    }

    private static func byPrefix(_ id: String) -> BrowseTarget? {
        let matches: (String...) -> Bool = { $0.contains(where: id.hasPrefix) }
        if matches("MPRE", "OLAK", "VLOLAK") {
            return .album(AlbumID(id))
        }
        if matches("VL", "PL", "VM", "RD") {
            return .playlist(PlaylistID(id))
        }
        if matches("MPSPP") {
            return .podcastShow(id)
        }
        if matches("MPED") {
            return .podcastEpisode
        }
        let channelID = ChannelID(id)
        return channelID.isChannel ? .artist(channelID) : nil
    }
}
