import Foundation

struct YouTubePlayingVideo: Identifiable, Hashable {
    let videoId: String
    var title: String?
    var channelName: String?
    var channelId: String?
    var thumbnailURL: URL?
    var viewCountText: String?
    var publishedText: String?
    var duration: TimeInterval?

    var id: String {
        self.videoId
    }

    var displayTitle: String {
        self.title ?? String(localized: "YouTube video")
    }
}

extension YouTubePlayingVideo {
    init(_ card: YouTubeVideo) {
        self.init(
            videoId: card.videoId,
            title: card.title,
            channelName: card.channelName,
            channelId: card.channelId,
            thumbnailURL: card.thumbnailURL,
            viewCountText: card.viewCountText,
            publishedText: card.publishedText,
            duration: card.lengthText.flatMap(ParsingHelpers.parseDuration)
        )
    }

    init(_ short: YouTubeShort) {
        self.init(
            videoId: short.videoId,
            title: short.title,
            channelName: short.channelName,
            channelId: short.channelId,
            thumbnailURL: short.thumbnailURL,
            viewCountText: short.viewCountText
        )
    }

    mutating func learn(from page: WatchNextData) {
        self.title = page.videoTitle ?? self.title
        self.channelName = page.channel?.name ?? self.channelName
        self.channelId = page.channel?.channelId ?? self.channelId
        self.viewCountText = page.viewCountText ?? self.viewCountText
        self.publishedText = page.publishedText ?? self.publishedText
    }
}
