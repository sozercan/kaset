import Foundation

struct YouTubeHomeBundle {
    var feed: Page<YouTubeVideo>
    var shorts: [YouTubeVideo] = []
    var chips: [YouTubeHomeChip] = []
    var shelves: [YouTubeHomeSection] = []
}
