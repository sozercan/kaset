import Foundation
import YouTubeAskCore

struct YouTubeAskAccountBinding: Equatable, Sendable, YouTubeAskRedacted {
    fileprivate let scopeID: String

    init(scopeID: String) {
        self.scopeID = scopeID
    }
}
