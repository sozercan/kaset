import AppKit
import Testing
import WebKit
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct PlaybackSpaceKeyMonitorTests {
    private static func window(identifier: String = MainWindowLayout.sceneIdentifier, focusing responder: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier(identifier)
        window.contentView = responder
        window.makeFirstResponder(responder)
        return window
    }

    private static func claims(
        keyCode: UInt16 = 49,
        modifiers: NSEvent.ModifierFlags = [],
        isRepeat: Bool = false,
        window: NSWindow? = Self.window(focusing: FocusableTable())
    ) -> Bool {
        PlaybackSpaceKeyMonitor.shouldPlayPause(keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat, in: window)
    }

    @Test("Bare Space over a focused native list is claimed, including with caps lock or numeric-pad flags")
    func claimsBareSpace() {
        #expect(Self.claims())
        #expect(Self.claims(modifiers: [.capsLock, .numericPad]))
        #expect(Self.claims(window: Self.window(focusing: FocusableOutline())))
    }

    @Test("Other keys, modifiers, and repeats are left alone", arguments: [
        (UInt16(0), NSEvent.ModifierFlags(), false),
        (49, .command, false),
        (49, .option, false),
        (49, .shift, false),
        (49, .control, false),
        (49, NSEvent.ModifierFlags(), true),
    ])
    func ignoresOtherKeys(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, isRepeat: Bool) {
        #expect(!Self.claims(keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat))
    }

    @Test("Space is left to other windows and to non-list focus such as controls, text, and web content")
    func ignoresOtherFocus() {
        #expect(!Self.claims(window: nil))
        #expect(!Self.claims(window: Self.window(identifier: "settings", focusing: FocusableTable())))
        #expect(!Self.claims(window: Self.window(focusing: NSButton())))
        #expect(!Self.claims(window: Self.window(focusing: NSTextView())))
        #expect(!Self.claims(window: Self.window(focusing: WKWebView())))
    }
}

private final class FocusableTable: NSTableView {
    override var acceptsFirstResponder: Bool {
        true
    }
}

private final class FocusableOutline: NSOutlineView {
    override var acceptsFirstResponder: Bool {
        true
    }
}
