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
