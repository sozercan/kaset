import Foundation

struct YouTubePlaylistDetail: Hashable {
    let playlist: YouTubePlaylist
    let videos: [YouTubeVideo]
    var next: String?
}
