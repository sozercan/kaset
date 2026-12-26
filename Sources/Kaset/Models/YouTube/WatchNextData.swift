import Foundation

struct WatchNextData {
    var videoTitle: String?
    var viewCountText: String?
    var publishedText: String?
    var channel: YouTubeChannel?
    var related: [YouTubeVideo] = []
    var chapters: [YouTubeChapter] = []
    var descriptionText: String?
    var isSubscribed = false
    var rating: YouTubeRating?
    var commentsContinuation: String?

    static let empty = WatchNextData()
}
