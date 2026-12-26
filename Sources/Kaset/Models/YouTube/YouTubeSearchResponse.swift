import Foundation

struct YouTubeSearchResponse {
    var videos: [YouTubeVideo] = []
    var shorts: [YouTubeShort] = []
    var channels: [YouTubeChannel] = []
    var playlists: [YouTubePlaylist] = []
    var next: String?

    static let empty = YouTubeSearchResponse()

    var isEmpty: Bool {
        self.videos.isEmpty && self.shorts.isEmpty && self.channels.isEmpty && self.playlists.isEmpty
    }

    mutating func append(_ page: YouTubeSearchResponse) {
        self.videos = Self.merge(self.videos, page.videos, id: \.videoId)
        self.shorts = Self.merge(self.shorts, page.shorts, id: \.videoId)
        self.channels = Self.merge(self.channels, page.channels, id: \.channelId)
        self.playlists = Self.merge(self.playlists, page.playlists, id: \.id)
        self.next = page.next
    }

    private static func merge<Item>(_ existing: [Item], _ incoming: [Item], id: (Item) -> String) -> [Item] {
        var seen = Set(existing.map(id))
        return existing + incoming.filter { seen.insert(id($0)).inserted }
    }
}
