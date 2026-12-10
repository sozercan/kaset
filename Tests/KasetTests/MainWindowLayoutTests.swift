import AppKit
import Testing
@testable import Kaset

@Suite(.tags(.model))
@MainActor
struct MainWindowLayoutTests {
    @Test("Layout constants match the SwiftUI content floor")
    func constants() {
        #expect(MainWindowLayout.aiTaskSurfaceTopPadding == 72)
        #expect(MainWindowLayout.minimumContentSize == NSSize(width: MainWindowLayout.minimumWidth, height: MainWindowLayout.minimumHeight))
    }

    @Test("Primary window identity survives title changes and excludes other windows")
    func primaryWindowIdentity() {
        func window(identifier: String? = nil, title: String = "Home") -> NSWindow {
            let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.identifier = identifier.map { NSUserInterfaceItemIdentifier($0) }
            window.title = title
            return window
        }
        #expect(MainWindowLayout.isPrimaryWindow(window(identifier: MainWindowLayout.sceneIdentifier)))
        #expect(MainWindowLayout.isPrimaryWindow(window(title: "Kaset")))
        #expect(!MainWindowLayout.isPrimaryWindow(window(identifier: "settings", title: "Settings")))
    }

    @Test("Undersized restored primary windows expand to the minimum content size")
    func clampsUndersizedWindow() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("MainWindowLayoutTests.\(UUID().uuidString)")
        defer { window.setFrameAutosaveName("") }

        MainWindowLayout.configureKnownPrimaryWindow(window)

        let size = window.contentRect(forFrameRect: window.frame).size
        #expect(size.width >= MainWindowLayout.minimumWidth)
        #expect(size.height >= MainWindowLayout.minimumHeight)
        #expect(window.contentMinSize == MainWindowLayout.minimumContentSize)
    }

    @Test("Persistent player mounts for authenticated preload or guest playback")
    func persistentPlayerMounting() {
        #expect(MainWindow.shouldMountPersistentPlayer(isLoggedIn: true, pendingVideoId: nil, isPendingRestoredLoadDeferred: false, showVideo: false))
        #expect(MainWindow.shouldMountPersistentPlayer(isLoggedIn: false, pendingVideoId: "public-video", isPendingRestoredLoadDeferred: false, showVideo: false))
        #expect(!MainWindow.shouldMountPersistentPlayer(isLoggedIn: false, pendingVideoId: nil, isPendingRestoredLoadDeferred: false, showVideo: false))
    }

    @Test("Persistent player defers guest restoration and respects video window ownership", arguments: [true, false])
    func persistentPlayerMountingRespectsPlaybackState(isLoggedIn: Bool) {
        #expect(MainWindow.shouldMountPersistentPlayer(
            isLoggedIn: isLoggedIn, pendingVideoId: "restored-video", isPendingRestoredLoadDeferred: true, showVideo: false
        ) == isLoggedIn)
        #expect(!MainWindow.shouldMountPersistentPlayer(
            isLoggedIn: isLoggedIn, pendingVideoId: "playing-video", isPendingRestoredLoadDeferred: false, showVideo: true
        ))
        #expect(!MainWindow.shouldMountPersistentPlayer(
            isLoggedIn: isLoggedIn, pendingVideoId: "restored-video", isPendingRestoredLoadDeferred: true, showVideo: true
        ))
        #expect(!MainWindow.shouldMountPersistentPlayer(
            isLoggedIn: isLoggedIn, pendingVideoId: "playing-video", isPendingRestoredLoadDeferred: false, showVideo: false, includesMusic: false
        ))
    }
}
