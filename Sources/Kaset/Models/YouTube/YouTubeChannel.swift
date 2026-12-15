import Foundation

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
