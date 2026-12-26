import Foundation

enum YouTubePlaylistReference: Hashable {
    case liked
    case watchLater
    case list(id: String)

    init(playlistId: String) {
        self = switch playlistId {
        case Self.liked.playlistId: .liked
        case Self.watchLater.playlistId: .watchLater
        default: .list(id: playlistId)
        }
    }

    var playlistId: String {
        switch self {
        case .liked: "LL"
        case .watchLater: "WL"
        case let .list(id): id
        }
    }

    var browseId: String {
        "VL\(self.playlistId)"
    }
}

struct YouTubePlaylist: Identifiable, Hashable {
    enum Source: Hashable {
        case playlist(YouTubePlaylistReference)
        case mix(id: String, startingAt: String)
    }

    var source: Source
    var title: String
    var channelName: String?
    var videoCountText: String?
    var thumbnailURL: URL?

    var id: String {
        switch self.source {
        case let .playlist(reference): reference.playlistId
        case let .mix(id, _): id
        }
    }
}
