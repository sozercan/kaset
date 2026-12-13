import Foundation
import YouTubeAskCore

struct YouTubeAskMessage: Identifiable, Sendable {
    enum Role: Sendable {
        case user
        case assistant
    }

    var id = UUID()
    let role: Role
    let text: String
    var wasTruncated = false
}
