import AppKit
import SwiftUI
import Testing
@testable import Kaset

struct NavigationForwardHistoryTests {
    @Test("Initial history cannot go forward")
    func initialHistoryIsEmpty() {
        var history = NavigationForwardHistory<[String]>()
        history.syncInitial([])

        #expect(!history.canGoForward)
        #expect(history.popForward() == nil)
    }

    @Test("Programmatic back and forward round-trips across multiple levels")
    func multiLevelBackAndForward() {
        var history = NavigationForwardHistory<[String]>()

        history.syncInitial(["artist", "album", "related"])
        #expect(!history.canGoForward)

        history.recordBack(from: ["artist", "album", "related"], to: ["artist", "album"])
        history.recordExternalChange(
            from: ["artist", "album", "related"],
            oldCount: 3,
            to: ["artist", "album"],
            newCount: 2
        )
        #expect(history.canGoForward)
        #expect(history.forwardStack == [["artist", "album", "related"]])

        history.recordBack(from: ["artist", "album"], to: ["artist"])
        history.recordExternalChange(from: ["artist", "album"], oldCount: 2, to: ["artist"], newCount: 1)
        history.recordBack(from: ["artist"], to: [])
        history.recordExternalChange(from: ["artist"], oldCount: 1, to: [], newCount: 0)
        #expect(history.forwardStack == [
            ["artist", "album", "related"],
            ["artist", "album"],
            ["artist"],
        ])

        let firstForward = history.popForward()
        #expect(firstForward == ["artist"])
        history.recordExternalChange(from: [], oldCount: 0, to: ["artist"], newCount: 1)
        #expect(history.canGoForward)

        let secondForward = history.popForward()
        #expect(secondForward == ["artist", "album"])
        history.recordExternalChange(from: ["artist"], oldCount: 1, to: ["artist", "album"], newCount: 2)
        #expect(history.canGoForward)

        let thirdForward = history.popForward()
        #expect(thirdForward == ["artist", "album", "related"])
        history.recordExternalChange(
            from: ["artist", "album"],
            oldCount: 2,
            to: ["artist", "album", "related"],
            newCount: 3
        )
        #expect(!history.canGoForward)
        #expect(history.popForward() == nil)
    }

    @Test("External single-level pop such as toolbar back records forward history")
    func externalSinglePopRecordsForwardHistory() {
        var history = NavigationForwardHistory<[String]>()
        history.syncInitial(["artist", "album"])

        history.recordExternalChange(from: ["artist", "album"], oldCount: 2, to: ["artist"], newCount: 1)
        #expect(history.canGoForward)
        #expect(history.popForward() == ["artist", "album"])
    }

    @Test("Rapid double back before SwiftUI onChange preserves intermediate snapshots")
    func rapidCoalescedDoubleBack() {
        var history = NavigationForwardHistory<[String]>()
        history.syncInitial(["a", "b", "c"])

        history.recordBack(from: ["a", "b", "c"], to: ["a", "b"])
        history.recordBack(from: ["a", "b"], to: ["a"])

        history.recordExternalChange(from: ["a", "b", "c"], oldCount: 3, to: ["a"], newCount: 1)

        #expect(history.forwardStack == [["a", "b", "c"], ["a", "b"]])
        #expect(history.popForward() == ["a", "b"])
        #expect(history.popForward() == ["a", "b", "c"])
        #expect(!history.canGoForward)
    }

    @Test("Rapid back followed by forward in the same render turn leaves no stale pending state")
    func rapidBackThenForwardSameTurn() {
        var history = NavigationForwardHistory<[String]>()
        history.syncInitial(["a", "b"])

        history.recordBack(from: ["a", "b"], to: ["a"])
        #expect(history.popForward() == ["a", "b"])
        #expect(!history.canGoForward)

        history.recordExternalChange(from: ["a", "b"], oldCount: 2, to: ["a"], newCount: 1)
        #expect(history.canGoForward)
        #expect(history.forwardStack == [["a", "b"]])
    }

    @Test("Pushing a new destination after going back clears forward history")
    func branchingPushClearsForwardStack() {
        var history = NavigationForwardHistory<[String]>()
        history.syncInitial(["a", "b"])

        history.recordBack(from: ["a", "b"], to: ["a"])
        history.recordExternalChange(from: ["a", "b"], oldCount: 2, to: ["a"], newCount: 1)
        #expect(history.canGoForward)

        history.recordExternalChange(from: ["a"], oldCount: 1, to: ["a", "c"], newCount: 2)
        #expect(!history.canGoForward)
    }

    @Test("Multi-level jump to root and same-depth replacement clear forward history")
    func multiLevelResetAndReplacementClearForwardStack() {
        var history = NavigationForwardHistory<[String]>()
        history.syncInitial(["a", "b", "c"])

        history.recordBack(from: ["a", "b", "c"], to: ["a", "b"])
        history.recordExternalChange(from: ["a", "b", "c"], oldCount: 3, to: ["a", "b"], newCount: 2)
        #expect(history.canGoForward)

        history.recordExternalChange(from: ["a", "b"], oldCount: 2, to: [], newCount: 0)
        #expect(!history.canGoForward)

        history.recordExternalChange(from: [], oldCount: 0, to: ["x", "y"], newCount: 2)
        history.recordExternalChange(from: ["x", "y"], oldCount: 2, to: ["x"], newCount: 1)
        #expect(history.canGoForward)

        history.recordExternalChange(from: ["x"], oldCount: 1, to: ["z"], newCount: 1)
        #expect(!history.canGoForward)
    }

    @Test("Forward history trims oldest entries past max depth")
    func forwardHistoryCapsDepth() {
        var history = NavigationForwardHistory<[Int]>()
        let total = NavigationForwardHistory<[Int]>.maxDepth + 10
        history.syncInitial(Array(0 ..< total))

        for depth in stride(from: total, to: 0, by: -1) {
            let oldPath = Array(0 ..< depth)
            let newPath = Array(0 ..< (depth - 1))
            history.recordExternalChange(from: oldPath, oldCount: depth, to: newPath, newCount: depth - 1)
        }

        #expect(history.forwardStack.count == NavigationForwardHistory<[Int]>.maxDepth)
        #expect(history.popForward() == [0])
    }

    @Test("Clear discards forward history and syncs current path")
    func clearResetsHistory() {
        var history = NavigationForwardHistory<[String]>()
        history.syncInitial(["a"])
        history.recordExternalChange(from: ["a"], oldCount: 1, to: [], newCount: 0)
        #expect(history.canGoForward)

        history.clear(currentPath: ["other"])
        #expect(!history.canGoForward)

        history.recordExternalChange(from: ["other"], oldCount: 1, to: [], newCount: 0)
        #expect(history.forwardStack == [["other"]])
    }
}

struct NavigationMouseButtonTests {
    @Test("Standard mouse back and forward buttons map to directions")
    func standardButtonsMapToDirections() {
        #expect(NavigationMouseButton.direction(buttonNumber: 3, modifierFlags: []) == .back)
        #expect(NavigationMouseButton.direction(buttonNumber: 4, modifierFlags: []) == .forward)
    }

    @Test("Primary, secondary, middle, and unrecognized buttons are ignored")
    func otherButtonsAreIgnored() {
        for button in [0, 1, 2, 5, 6] {
            #expect(NavigationMouseButton.direction(buttonNumber: button, modifierFlags: []) == nil)
        }
    }

    @Test("Modifier keys block mouse navigation while lock and function flags do not")
    func modifierKeyFiltering() {
        let blocking: [NSEvent.ModifierFlags] = [.command, .option, .control, .shift]
        for modifier in blocking {
            #expect(NavigationMouseButton.direction(buttonNumber: 3, modifierFlags: modifier) == nil)
            #expect(NavigationMouseButton.direction(buttonNumber: 4, modifierFlags: modifier) == nil)
        }

        let allowed: NSEvent.ModifierFlags = [.capsLock, .numericPad, .function]
        #expect(NavigationMouseButton.direction(buttonNumber: 3, modifierFlags: allowed) == .back)
        #expect(NavigationMouseButton.direction(buttonNumber: 4, modifierFlags: allowed) == .forward)
    }
}

@MainActor
struct NavigationPathHistoryTests {
    @Test("Replacing a two-video branch with an unrelated watch request cannot be undone via Forward")
    func replacementIsNotBack() {
        let controller = NavigationPathHistoryController()
        let routes = ["a", "b", "c", "replacement"].map { YouTubeRoute.watch(MockYouTubeClient.makeVideo(videoId: $0)) }
        let previous = NavigationPath(Array(routes.prefix(2)))
        controller.recordExternalChange(from: NavigationPath(Array(routes.prefix(3))), to: previous)
        #expect(controller.canGoForward)
        controller.recordExternalChange(from: previous, to: NavigationPath([routes[3]]))
        #expect(!controller.canGoForward)
    }

    @Test("Deleting a renamed playlist clears the original Library route")
    func renamedPlaylist() throws {
        let controller = NavigationPathHistoryController()
        let original = TestFixtures.makePlaylist(id: "VLPL1", title: "Original")
        let updated = TestFixtures.makePlaylist(id: "PL1", title: "Renamed")
        let route = try #require(LibraryItem.playlist(original).navigationValue as? LibraryPlaylistRoute)
        let path = NavigationPath([route])
        controller.recordExternalChange(from: path, to: NavigationPath())
        #expect(controller.canGoForward)
        controller.beginDeletion(updated)
        #expect(!controller.canGoForward)
        controller.finishDeletion(updated.id, succeeded: true, path: NavigationPath())
        #expect(!controller.canGoForward)
    }

    @Test("Finishing deletion after browsing elsewhere preserves the new branch")
    func deletionAfterBranchChange() {
        let controller = NavigationPathHistoryController()
        let playlist = TestFixtures.makePlaylist(id: "playlist")
        let root = NavigationPath()
        let artist = NavigationPath(["artist"])
        controller.recordExternalChange(from: NavigationPath([LibraryPlaylistRoute(playlist: playlist)]), to: root)
        controller.beginDeletion(playlist)
        controller.recordExternalChange(from: root, to: artist)
        controller.recordExternalChange(from: artist, to: root)
        #expect(controller.canGoForward)
        controller.finishDeletion(playlist.id, succeeded: true, path: root)
        #expect(controller.canGoForward)
    }

    @Test("Library deletion blocks Forward while pending and clears it only on success")
    func retryDeletion() {
        let controller = NavigationPathHistoryController()
        let root = NavigationPath()
        let playlist = TestFixtures.makePlaylist(id: "playlist")
        controller.recordExternalChange(from: NavigationPath([LibraryPlaylistRoute(playlist: playlist)]), to: root)
        controller.beginDeletion(TestFixtures.makePlaylist(id: "unrelated"))
        controller.finishDeletion("unrelated", succeeded: true, path: root)
        #expect(controller.canGoForward)
        controller.beginDeletion(playlist)
        #expect(!controller.canGoForward)
        controller.finishDeletion("playlist", succeeded: false, path: root)
        #expect(controller.canGoForward)
        controller.beginDeletion(playlist)
        controller.finishDeletion("playlist", succeeded: true, path: root)
        #expect(!controller.canGoForward)
    }

    @Test("Mouse buttons use the event window's visible stack, independent of the swipe setting")
    func mouseTarget() {
        let monitor = NavigationSwipeMonitor.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let target = NavigationSwipeTargetView()
        target.supportsSwipe = false
        window.contentView?.addSubview(target)
        var depth = 1
        target.action = NavigationSwipeBackAction(canGoBack: { depth > 0 }, goBack: { depth -= 1 }, canGoForward: { depth == 0 }, goForward: { depth += 1 })
        monitor.register(target)
        defer {
            monitor.unregister(target)
            window.close()
        }
        #expect(!monitor.handleMouseDown(buttonNumber: 3, modifierFlags: [], window: nil))
        #expect(monitor.handleMouseDown(buttonNumber: 3, modifierFlags: [], window: window))
        #expect(depth == 0)
        target.isHidden = true
        #expect(!monitor.handleMouseDown(buttonNumber: 4, modifierFlags: [], window: window))
        target.isHidden = false
        #expect(monitor.handleMouseDown(buttonNumber: 4, modifierFlags: [], window: window))
        #expect(depth == 1)
    }

    @Test("Deleting a detail discards its route and the old forward branch")
    func deletion() {
        let controller = NavigationPathHistoryController()
        var path = NavigationPath(["playlist", "artist"])
        let binding = Binding(get: { path }, set: { path = $0 })
        controller.syncInitial(path)
        controller.goBack(path: binding)
        let playlist = path
        controller.discardCurrent(path: binding)
        controller.recordExternalChange(from: playlist, to: path)
        #expect(path.isEmpty)
        #expect(!controller.canGoForward)
    }

    @Test("Resetting the account at the root removes old forward destinations")
    func accountReset() {
        let controller = NavigationPathHistoryController()
        let root = NavigationPath()
        controller.recordExternalChange(from: NavigationPath(["previous-account"]), to: root)
        #expect(controller.canGoForward)
        controller.reset(to: root)
        #expect(!controller.canGoForward)
    }

    @Test("NavigationPathHistoryController drives back and forward on a NavigationPath binding")
    func pathHistoryControllerBackAndForward() {
        let controller = NavigationPathHistoryController()
        var path = NavigationPath()
        let binding = Binding(get: { path }, set: { path = $0 })
        controller.syncInitial(path)

        let initial = path
        path.append("artist-1")
        controller.recordExternalChange(from: initial, to: path)
        let afterArtist = path
        path.append("album-1")
        controller.recordExternalChange(from: afterArtist, to: path)

        #expect(path.count == 2)
        #expect(!controller.canGoForward)

        controller.goBack(path: binding)
        #expect(path.count == 1)
        #expect(controller.canGoForward)

        controller.goBack(path: binding)
        #expect(path.isEmpty)
        #expect(controller.canGoForward)

        controller.goForward(path: binding)
        #expect(path.count == 1)
        #expect(controller.canGoForward)

        controller.goForward(path: binding)
        #expect(path.count == 2)
        #expect(!controller.canGoForward)

        controller.reset(to: NavigationPath())
        #expect(!controller.canGoForward)
    }
}
