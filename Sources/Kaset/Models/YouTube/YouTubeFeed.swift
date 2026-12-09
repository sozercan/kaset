import Foundation

struct YouTubeHomeSection: Identifiable {
    enum Kind: Hashable {
        case continueWatching
        case shelf
        case topic
    }

    let id: String
    let title: String
    var videos: [YouTubeVideo]
    let kind: Kind
}

struct YouTubeHomeChip: Identifiable {
    let title: String
    let continuation: String

    var id: String {
        self.title
    }
}

struct YouTubeHomeBundle {
    var feed: Page<YouTubeVideo>
    var shorts: [YouTubeVideo] = []
    var chips: [YouTubeHomeChip] = []
    var shelves: [YouTubeHomeSection] = []
}

enum YouTubeBrowseFeed: Hashable {
    case destination(YouTubeDestination)
    case subscriptions
    case history
}

struct YouTubeChapter: Identifiable, Hashable {
    let videoId: String?
    let title: String
    let startTime: TimeInterval
    var endTime: TimeInterval?
    var timeText: String?
    var thumbnailURL: URL?

    var id: String {
        "\(self.videoId ?? "")-\(Int((self.startTime * 1000).rounded()))-\(self.title)"
    }
}

struct YouTubeSearchResponse {
    var videos: [YouTubeVideo] = []
    var channels: [YouTubeChannel] = []
    var playlists: [YouTubePlaylist] = []
    var next: String?

    static let empty = YouTubeSearchResponse()

    var isEmpty: Bool {
        self.videos.isEmpty && self.channels.isEmpty && self.playlists.isEmpty
    }

    mutating func append(_ page: YouTubeSearchResponse) {
        self.videos += page.videos.filter { video in !self.videos.contains { $0.videoId == video.videoId } }
        self.channels += page.channels.filter { channel in !self.channels.contains { $0.channelId == channel.channelId } }
        self.playlists += page.playlists.filter { playlist in !self.playlists.contains { $0.playlistId == playlist.playlistId } }
        self.next = page.next
    }
}

enum YouTubeSearchFilter: String, CaseIterable, Identifiable {
    case all
    case videos
    case channels
    case playlists

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .all: String(localized: "All")
        case .videos: String(localized: "Videos")
        case .channels: String(localized: "Channels")
        case .playlists: String(localized: "Playlists")
        }
    }

    var params: String? {
        switch self {
        case .all: nil
        case .videos: "EgIQAQ=="
        case .channels: "EgIQAg=="
        case .playlists: "EgIQAw=="
        }
    }
}

struct WatchNextData {
    var videoTitle: String?
    var viewCountText: String?
    var publishedText: String?
    var channel: YouTubeChannel?
    var related: [YouTubeVideo] = []
    var chapters: [YouTubeChapter] = []
    var descriptionText: String?
    var isSubscribed = false
    var commentsContinuation: String?

    static let empty = WatchNextData()
}

struct YouTubeWatchPage {
    let data: WatchNextData
    let askBootstrap: YouTubeAskBootstrap?
}

enum YouTubeDestination: String, CaseIterable, Identifiable {
    case gaming
    case news
    case sports
    case live
    case fashion
    case learning

    var id: String {
        rawValue
    }

    var browseId: String {
        "FE\(rawValue)_destination"
    }

    var displayName: String {
        switch self {
        case .gaming: String(localized: "Gaming")
        case .news: String(localized: "News")
        case .sports: String(localized: "Sports")
        case .live: String(localized: "Live")
        case .fashion: String(localized: "Fashion & Beauty")
        case .learning: String(localized: "Learning")
        }
    }
}

struct YouTubeComment: Identifiable, Hashable {
    struct Actions: Hashable {
        var like: String?
        var unlike: String?
        var dislike: String?
        var undislike: String?
        var replyParams: String?
        var replyMention: String?
    }

    let id: String
    let author: String
    var authorAvatarURL: URL?
    let text: String
    var publishedText: String?
    var likeCountText: String?
    var authorChannelId: String?
    var actions = Actions()
    var repliesContinuation: String?
}

struct YouTubeCommentsPage {
    var comments: [YouTubeComment] = []
    var next: String?
    var createCommentParams: String?
}

struct YouTubeCaptionTrack: Identifiable, Hashable {
    let languageCode: String
    let displayName: String

    var id: String {
        self.languageCode
    }
}

struct YouTubeAudioTrack: Identifiable, Hashable {
    let id: String
    let displayName: String
    let isOriginal: Bool
    let isAutoDubbed: Bool
}

enum YouTubeQuality {
    static func displayName(for level: String) -> String {
        switch level {
        case "highres": "4320p (8K)"
        case "hd2880": "2880p"
        case "hd2160": "2160p (4K)"
        case "hd1440": "1440p"
        case "hd1080": "1080p"
        case "hd720": "720p"
        case "large": "480p"
        case "medium": "360p"
        case "small": "240p"
        case "tiny": "144p"
        case "auto": String(localized: "Auto")
        default: level
        }
    }
}

enum YouTubeRating {
    case like
    case dislike
    case none

    var endpoint: String {
        switch self {
        case .like: "like/like"
        case .dislike: "like/dislike"
        case .none: "like/removelike"
        }
    }
}
