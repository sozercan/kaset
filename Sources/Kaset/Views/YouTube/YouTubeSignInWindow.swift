import AppKit

@MainActor
final class YouTubeSignInWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let onClose: @MainActor () -> Void

    init(page: NSView, onClose: @escaping @MainActor () -> Void) {
        self.window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 720),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        self.onClose = onClose
        super.init()
        page.removeFromSuperview()
        self.window.title = String(localized: "Sign in with Google")
        self.window.isReleasedWhenClosed = false
        self.window.contentView = page
        self.window.delegate = self
        self.window.center()
        self.window.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        self.window.delegate = nil
        self.window.contentView = nil
        self.window.orderOut(nil)
    }

    func windowWillClose(_: Notification) {
        self.onClose()
    }
}
