import Foundation
import YouTubeAskCore

enum YouTubeAskPresentationError: Equatable, Sendable {
    case authentication
    case rateLimited
    case preparation
    case restartRequired
}
