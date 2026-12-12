import AppKit
import Foundation
import Testing
@testable import Kaset

@Suite("AppDelegate window lifecycle", .serialized)
@MainActor
struct AppDelegateWindowLifecycleTests {
    @Test("Window accessor registers the main window, and close/reopen keep its content")
    func closeHidesAndReopenReveals() {
        let delegate = AppDelegate()
        let autosaveKey = "NSWindow Frame \(MainWindowLayout.autosaveName)"
        let previousAutosave = UserDefaults.standard.object(forKey: autosaveKey)
        let accessor = WindowAccessorView()
        accessor.onWindow = delegate.registerMainWindow
        let window = MainWindowLifecycleSpy(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = "Home"
        defer {
            window.setFrameAutosaveName("")
            UserDefaults.standard.set(previousAutosave, forKey: autosaveKey)
        }

        window.contentView = accessor
        #expect(window.delegate === delegate)
        #expect(window.contentMinSize == MainWindowLayout.minimumContentSize)
        #expect(window.contentRect(forFrameRect: window.frame).width >= MainWindowLayout.minimumWidth)

        #expect(!delegate.windowShouldClose(window))
        #expect(window.orderOutCallCount == 1)
        #expect(delegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: false))
        #expect(window.makeKeyAndOrderFrontCallCount == 1)
        #expect(window.contentView === accessor)
    }

    @Test("Auxiliary player windows are never registered as the main window")
    func auxiliaryWindowsAreIgnored() {
        let delegate = AppDelegate()
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier(AccessibilityID.MiniPlayer.container)

        delegate.registerMainWindow(window)

        #expect(window.delegate == nil)
    }
}

@MainActor
private final class MainWindowLifecycleSpy: NSWindow {
    private(set) var orderOutCallCount = 0
    private(set) var makeKeyAndOrderFrontCallCount = 0

    override func orderOut(_ sender: Any?) {
        self.orderOutCallCount += 1
        super.orderOut(sender)
    }

    override func makeKeyAndOrderFront(_: Any?) {
        self.makeKeyAndOrderFrontCallCount += 1
    }
}
