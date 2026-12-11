import Foundation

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
