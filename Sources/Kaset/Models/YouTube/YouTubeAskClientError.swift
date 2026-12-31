import Foundation
import YouTubeAskCore

enum YouTubeAskClientError: Error, Equatable, Sendable {
    case authenticationRequired
    case sessionChanged
    case rateLimited
    case responseTooLarge
    case invalidResponse
    case unavailable
}
