import Foundation
import YouTubeAskCore

protocol YouTubeAskRedacted: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {}

extension YouTubeAskRedacted {
    var description: String {
        "<redacted \(type(of: self))>"
    }

    var debugDescription: String {
        self.description
    }

    var customMirror: Mirror {
        Mirror(reflecting: self.description)
    }
}
