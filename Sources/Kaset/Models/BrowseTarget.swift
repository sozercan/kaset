import Foundation
import MusicCatalog

enum BrowseTarget: Hashable {
    case album(AlbumID)
    case playlist(PlaylistID)
    case artist(ChannelID)
    case profile(ChannelID)
    case podcastShow(String)
    case podcastEpisode

    init?(browseId: String, pageType: String? = nil) {
        switch MusicItemKind(browseID: browseId, pageType: pageType) {
        case .album: self = .album(AlbumID(browseId))
        case .playlist: self = .playlist(PlaylistID(browseId))
        case .artist: self = .artist(ChannelID(browseId))
        case .profile: self = .profile(ChannelID(browseId))
        case .podcastShow: self = .podcastShow(browseId)
        case .podcastEpisode: self = .podcastEpisode
        case .song, .video, nil: return nil
        }
    }

    var album: AlbumID? {
        guard case let .album(id) = self else { return nil }
        return id
    }

    var playlist: PlaylistID? {
        guard case let .playlist(id) = self else { return nil }
        return id
    }
}
