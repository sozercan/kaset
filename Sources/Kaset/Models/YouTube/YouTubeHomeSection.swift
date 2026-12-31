import Foundation

struct YouTubeHomeSection: Identifiable {
    enum Kind: Hashable {
        case continueWatching
        case shelf
        case topic
    }

    let id: String
    let title: String
    var videos: [YouTubeVideo]
    let kind: Kind
}
