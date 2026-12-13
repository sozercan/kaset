import Foundation

enum YouTubeRating {
    case like
    case dislike
    case none

    var endpoint: String {
        switch self {
        case .like: "like/like"
        case .dislike: "like/dislike"
        case .none: "like/removelike"
        }
    }
}
