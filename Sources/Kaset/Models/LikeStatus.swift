import Foundation

enum LikeStatus: String, Codable, Equatable {
    case like = "LIKE"
    case dislike = "DISLIKE"
    case indifferent = "INDIFFERENT"
}

struct FeedbackTokens: Codable, Hashable {
    let add: String?
    let remove: String?
}
