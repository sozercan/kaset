import Foundation

struct YouTubeShort: Identifiable, Hashable {
    var videoId: String
    var title: String
    var channelName: String?
    var channelId: String?
    var viewCountText: String?
    var thumbnailURL: URL?

    var id: String {
        self.videoId
    }
}
