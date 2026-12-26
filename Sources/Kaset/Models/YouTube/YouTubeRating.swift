enum YouTubeRating {
    case like
    case dislike
    case neutral

    init?(likeStatus: String?) {
        switch likeStatus {
        case "LIKE": self = .like
        case "DISLIKE": self = .dislike
        case "INDIFFERENT": self = .neutral
        default: return nil
        }
    }

    var endpoint: String {
        switch self {
        case .like: "like/like"
        case .dislike: "like/dislike"
        case .neutral: "like/removelike"
        }
    }
}

enum YouTubeWatchLaterStatus {
    case saved
    case notSaved
}
