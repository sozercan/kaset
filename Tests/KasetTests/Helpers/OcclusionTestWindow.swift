import AppKit

@MainActor
final class OcclusionTestWindow: NSWindow {
    var reportedOcclusionState: NSWindow.OcclusionState = .visible

    override var occlusionState: NSWindow.OcclusionState {
        self.reportedOcclusionState
    }

    func setVisibleForTesting(_ visible: Bool) {
        self.reportedOcclusionState = visible ? .visible : []
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self)
    }
}
