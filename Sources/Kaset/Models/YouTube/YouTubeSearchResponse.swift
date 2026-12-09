import Foundation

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
