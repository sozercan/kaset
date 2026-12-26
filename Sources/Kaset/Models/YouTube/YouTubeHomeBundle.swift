import Foundation

struct YouTubeHomeBundle {
    var feed: Page<YouTubeVideo>
    var shorts: [YouTubeShort] = []
    var chips: [YouTubeHomeChip] = []
    var shelves: [YouTubeHomeSection] = []
}
