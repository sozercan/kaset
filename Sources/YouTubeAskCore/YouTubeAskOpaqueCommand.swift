import Foundation

package protocol YouTubeAskOpaqueCommand: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {}

package extension YouTubeAskOpaqueCommand {
    var description: String {
        "<redacted YouTube Ask command>"
    }

    var debugDescription: String {
        self.description
    }

    var customMirror: Mirror {
        Mirror(reflecting: self.description)
    }
}

package struct YouTubeAskContinuationCommand: YouTubeAskOpaqueCommand {
    let continuation: String

    package init(_ continuation: String) {
        self.continuation = continuation
    }
}

package struct YouTubeAskFreeTextCommand: YouTubeAskOpaqueCommand {
    let continuation: String
    let clickTrackingParams: String

    package init(continuation: String, clickTrackingParams: String) {
        self.continuation = continuation
        self.clickTrackingParams = clickTrackingParams
    }
}
