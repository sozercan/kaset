import Foundation

struct YouTubeVideo: Identifiable, Hashable {
    var videoId: String
    var title: String
    var channelName: String?
    var channelId: String?
    var lengthText: String?
    var viewCountText: String?
    var publishedText: String?
    var thumbnailURL: URL?
    var isLive = false
    var isShort = false
    var watchedPercent: Int?
    var feedbackActions: [YouTubeFeedbackAction] = []

    var id: String {
        self.videoId
    }
}

struct YouTubeChannel: Identifiable, Hashable {
    var channelId: String
    var name: String
    var handle: String?
    var subscriberCountText: String?
    var descriptionSnippet: String?
    var thumbnailURL: URL?

    var id: String {
        self.channelId
    }
}

struct YouTubePlaylist: Identifiable, Hashable {
    var playlistId: String
    var title: String
    var channelName: String?
    var videoCountText: String?
    var thumbnailURL: URL?
    var firstVideoId: String?

    var id: String {
        self.playlistId
    }
}

struct YouTubeChannelDetail: Hashable {
    let channel: YouTubeChannel
    let videos: [YouTubeVideo]
}

struct YouTubePlaylistDetail: Hashable {
    let playlist: YouTubePlaylist
    let videos: [YouTubeVideo]
}

struct YouTubeFeedbackAction: Hashable {
    enum Kind: Hashable {
        case notInterested
        case dontRecommendChannel
    }

    let kind: Kind
    let title: String
    let feedbackToken: String
    let undoToken: String?
    let confirmationText: String?
    let undoTitle: String?

    var systemImage: String {
        switch self.kind {
        case .notInterested: "eye.slash"
        case .dontRecommendChannel: "person.crop.circle.badge.minus"
        }
    }
}
