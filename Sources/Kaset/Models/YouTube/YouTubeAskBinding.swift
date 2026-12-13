import Foundation
import YouTubeAskCore

struct YouTubeAskBinding: Equatable, Sendable, YouTubeAskRedacted {
    let videoID: String
    let authenticationGeneration: UInt64
    let account: YouTubeAskAccountBinding
    let session: UUID
}
