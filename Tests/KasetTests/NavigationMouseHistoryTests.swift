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
        history.syncInitial([])

        history.recordExternalChange(from: [], oldCount: 0, to: ["artist"], newCount: 1)
        history.recordExternalChange(from: ["artist"], oldCount: 1, to: ["artist", "album"], newCount: 2)
        history.recordExternalChange(
            from: ["artist", "album"],
            oldCount: 2,
            to: ["artist", "album", "related"],
            newCount: 3
        )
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

    @Test("Target ranking prefers priority, then pointer containment, then registration order")
    func targetRankingOrder() {
        let priorityCandidates = [
            NavigationMouseTargetCandidate(index: 0, priority: .stackRoot, containsPointer: true),
            NavigationMouseTargetCandidate(index: 1, priority: .pushedPage, containsPointer: false),
        ]
        #expect(NavigationMouseTargetCandidate.preferredIndex(from: priorityCandidates) == 1)

        let overrideCandidates = [
            NavigationMouseTargetCandidate(index: 0, priority: .pushedPage, containsPointer: true),
            NavigationMouseTargetCandidate(index: 1, priority: .presentedOverride, containsPointer: false),
        ]
        #expect(NavigationMouseTargetCandidate.preferredIndex(from: overrideCandidates) == 1)

        let containmentCandidates = [
            NavigationMouseTargetCandidate(index: 0, priority: .pushedPage, containsPointer: true),
            NavigationMouseTargetCandidate(index: 1, priority: .pushedPage, containsPointer: false),
        ]
        #expect(NavigationMouseTargetCandidate.preferredIndex(from: containmentCandidates) == 0)

        let recencyCandidates = [
            NavigationMouseTargetCandidate(index: 0, priority: .pushedPage, containsPointer: true),
            NavigationMouseTargetCandidate(index: 1, priority: .pushedPage, containsPointer: true),
        ]
        #expect(NavigationMouseTargetCandidate.preferredIndex(from: recencyCandidates) == 1)
    }
}

@MainActor
struct NavigationSwipeMonitorMouseTests {
    private func makeWindow(frame: NSRect = NSRect(x: 0, y: 0, width: 800, height: 600)) -> NSWindow {
        NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
    }

    @Test("Mouse back and forward buttons trigger navigation and consume paired mouse-up events")
    func backAndForwardConsumePairedUpEvents() {
        let monitor = NavigationSwipeMonitor(installsEventMonitor: false)
        let window = self.makeWindow()
        let target = NavigationSwipeTargetView(frame: NSRect(x: 200, y: 80, width: 600, height: 520))
        window.contentView?.addSubview(target)

        var backCount = 0
        var forwardCount = 0
        target.canGoBack = { true }
        target.onGoBack = { backCount += 1 }
        target.canGoForward = { true }
        target.onGoForward = { forwardCount += 1 }
        monitor.register(target)

        let handledBackDown = monitor.handleMouseDown(
            buttonNumber: NavigationMouseButton.backButtonNumber,
            modifierFlags: [],
            window: window,
            locationInWindow: NSPoint(x: 400, y: 300)
        )
        #expect(handledBackDown)
        #expect(backCount == 1)
        #expect(monitor.handleMouseUp(buttonNumber: NavigationMouseButton.backButtonNumber))
        #expect(!monitor.handleMouseUp(buttonNumber: NavigationMouseButton.backButtonNumber))

        let handledForwardDown = monitor.handleMouseDown(
            buttonNumber: NavigationMouseButton.forwardButtonNumber,
            modifierFlags: [],
            window: window,
            locationInWindow: NSPoint(x: 400, y: 300)
        )
        #expect(handledForwardDown)
        #expect(forwardCount == 1)
        #expect(monitor.handleMouseUp(buttonNumber: NavigationMouseButton.forwardButtonNumber))
    }

    @Test("Mouse navigation works anywhere in the window including sidebar and player bar")
    func mouseNavigationWorksOutsideTargetBoundsInSameWindow() {
        let monitor = NavigationSwipeMonitor(installsEventMonitor: false)
        let window = self.makeWindow()
        let otherWindow = self.makeWindow()
        let target = NavigationSwipeTargetView(frame: NSRect(x: 220, y: 80, width: 580, height: 520))
        target.supportsSwipe = false
        window.contentView?.addSubview(target)

        var forwardCount = 0
        target.canGoForward = { true }
        target.onGoForward = { forwardCount += 1 }
        monitor.register(target)

        let overSidebar = monitor.handleMouseDown(
            buttonNumber: NavigationMouseButton.forwardButtonNumber,
            modifierFlags: [],
            window: window,
            locationInWindow: NSPoint(x: 50, y: 300)
        )
        #expect(overSidebar)
        #expect(forwardCount == 1)

        let inOtherWindow = monitor.handleMouseDown(
            buttonNumber: NavigationMouseButton.forwardButtonNumber,
            modifierFlags: [],
            window: otherWindow,
            locationInWindow: NSPoint(x: 400, y: 300)
        )
        #expect(!inOtherWindow)
        #expect(forwardCount == 1)
    }

    @Test("Higher-priority pushed target wins even when pointer is over stack root area")
    func pushedTargetTakesPrecedenceOverStackRoot() {
        let monitor = NavigationSwipeMonitor(installsEventMonitor: false)
        let window = self.makeWindow()

        let stackRoot = NavigationSwipeTargetView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        stackRoot.priority = .stackRoot
        stackRoot.supportsSwipe = false
        window.contentView?.addSubview(stackRoot)

        let pushedPage = NavigationSwipeTargetView(frame: NSRect(x: 200, y: 80, width: 600, height: 520))
        pushedPage.priority = .pushedPage
        window.contentView?.addSubview(pushedPage)

        var stackRootBack = 0
        var pushedPageBack = 0
        stackRoot.canGoBack = { true }
        stackRoot.onGoBack = { stackRootBack += 1 }
        pushedPage.canGoBack = { true }
        pushedPage.onGoBack = { pushedPageBack += 1 }

        monitor.register(stackRoot)
        monitor.register(pushedPage)

        let handled = monitor.handleMouseDown(
            buttonNumber: NavigationMouseButton.backButtonNumber,
            modifierFlags: [],
            window: window,
            locationInWindow: NSPoint(x: 400, y: 30)
        )
        #expect(handled)
        #expect(pushedPageBack == 1)
        #expect(stackRootBack == 0)
    }

    @Test("Unavailable direction and middle mouse button pass through untouched")
    func unavailableDirectionPassesThrough() {
        let monitor = NavigationSwipeMonitor(installsEventMonitor: false)
        let window = self.makeWindow()
        let target = NavigationSwipeTargetView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        window.contentView?.addSubview(target)

        target.canGoBack = { false }
        target.canGoForward = { false }
        monitor.register(target)

        #expect(!monitor.handleMouseDown(
            buttonNumber: NavigationMouseButton.backButtonNumber,
            modifierFlags: [],
            window: window,
            locationInWindow: NSPoint(x: 100, y: 100)
        ))
        #expect(!monitor.handleMouseUp(buttonNumber: NavigationMouseButton.backButtonNumber))

        #expect(!monitor.handleMouseDown(
            buttonNumber: 2,
            modifierFlags: [],
            window: window,
            locationInWindow: NSPoint(x: 100, y: 100)
        ))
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
