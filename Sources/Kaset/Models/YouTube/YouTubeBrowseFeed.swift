import Foundation

enum YouTubeBrowseFeed: Hashable {
    case destination(YouTubeDestination)
    case subscriptions
    case history
}
