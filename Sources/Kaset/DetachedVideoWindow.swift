import AppKit

@MainActor
enum DetachedVideoWindow {
    static func make(
        contentView: NSView,
        contentSize: NSSize,
        styleMask: NSWindow.StyleMask,
        title: String,
        identifier: String
    ) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        window.contentView = contentView
        window.isReleasedWhenClosed = false
        window.title = title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.backgroundColor = .black
        window.identifier = NSUserInterfaceItemIdentifier(identifier)
        return window
    }

    static func positionAtDefaultLocation(_ window: NSWindow) {
        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.visibleFrame
        let windowSize = window.frame.size
        let padding: CGFloat = 40
        window.setFrameOrigin(NSPoint(
            x: screenFrame.maxX - windowSize.width - padding,
            y: screenFrame.maxY - windowSize.height - padding
        ))
    }
}
