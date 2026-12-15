import AppKit

enum MainWindowLayout {
    static let sceneIdentifier = "main"
    static let autosaveName = "KasetMainWindow"
    static let minimumWidth: CGFloat = 980
    static let minimumHeight: CGFloat = 600
    static let defaultWidth: CGFloat = 1100
    static let defaultHeight: CGFloat = 760
    static let aiTaskSurfaceTopPadding: CGFloat = 72
    static let minimumContentSize = NSSize(width: minimumWidth, height: minimumHeight)

    @MainActor
    static func isPrimaryWindow(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue == self.sceneIdentifier
            || [self.sceneIdentifier, self.autosaveName].contains(window.frameAutosaveName)
            || window.title == "Kaset"
    }

    @MainActor
    static func configure(_ window: NSWindow) {
        if self.isPrimaryWindow(window) {
            self.configureKnownPrimaryWindow(window)
        }
    }

    @MainActor
    static func configureKnownPrimaryWindow(_ window: NSWindow) {
        if window.frameAutosaveName.isEmpty {
            window.setFrameAutosaveName(self.autosaveName)
        }
        window.contentMinSize = self.minimumContentSize
        let frame = window.frame
        let contentSize = window.contentRect(forFrameRect: frame).size
        guard contentSize.width < self.minimumWidth || contentSize.height < self.minimumHeight else { return }
        let clamped = NSSize(width: max(contentSize.width, self.minimumWidth), height: max(contentSize.height, self.minimumHeight))
        var expanded = frame
        expanded.size = window.frameRect(forContentRect: NSRect(origin: .zero, size: clamped)).size
        expanded.origin.y = frame.maxY - expanded.height
        window.setFrame(window.constrainFrameRect(expanded, to: window.screen), display: true)
    }
}
