import AppKit
import Testing
@testable import Kaset

@Suite("Player bar volume overlay layout", .tags(.model))
@MainActor
struct PlayerBarVolumeOverlayLayoutTests {
    @Test("Reversing a scroll gesture preserves the initial level, not the peak")
    func reverseScroll() {
        var wheel = VolumeScroll()
        let peak = wheel.adjustment(from: 0.2, delta: 0.4, at: 1)
        let muted = wheel.adjustment(from: peak.level, delta: -0.6, at: 1.1)
        #expect(muted.level == 0)
        #expect(muted.restore == 0.2)
        #expect(wheel.adjustment(from: 0.3, delta: -0.3, at: 2).restore == 0.3)
    }

    @Test("Volume scrolling ignores horizontal gestures and accounts for the natural scrolling preference")
    func volumeScrolling() {
        #expect(VolumeScroll.delta(x: 5, y: 1, precise: true, inverted: false) == nil)
        #expect(VolumeScroll.delta(x: 0, y: 1, precise: false, inverted: false) == 0.05)
        #expect(VolumeScroll.delta(x: 0, y: -1, precise: false, inverted: true) == 0.05)
        #expect(VolumeScroll.delta(x: 0, y: -4, precise: true, inverted: false) == -0.01)
        #expect(VolumeScroll.adjusted(Double(Float(0.05)), by: -0.05) == 0)
        #expect(VolumeScroll.adjusted(0.98, by: 0.05) == 1)
    }

    @MainActor @Test("The video player restores its own volume after Option-click mute")
    func videoMute() {
        let player = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController(), shouldPopOutOnNavigateAway: { true })
        player.volume = 0.42
        player.toggleMute()
        #expect(player.volume == 0)
        player.toggleMute()
        #expect(player.volume == 0.42)
        player.scrollVolume(by: -0.4)
        player.scrollVolume(by: -0.02)
        #expect(player.volume == 0)
        player.toggleMute()
        #expect(player.volume == 0.42)
    }

    private typealias Metrics = PlayerBarVolumeOverlayMetrics

    private let primaryVisibleFrame = NSRect(x: 0, y: 80, width: 1440, height: 795)
    private let secondaryFrame = NSRect(x: 1440, y: 300, width: 1920, height: 1080)
    private let secondaryVisibleFrame = NSRect(x: 1440, y: 300, width: 1920, height: 1055)

    @Test("Overlay sits above the anchor when there is room")
    func overlaySitsAboveAnchorWhenThereIsRoom() {
        let anchor = NSRect(x: 700, y: 120, width: 22, height: 22)
        let layout = Metrics.layout(anchorFrame: anchor, visibleFrame: self.primaryVisibleFrame)
        let content = Metrics.contentFrame(in: layout)

        #expect(layout.placement == .above)
        #expect(layout.frame.size == Metrics.hostSize)
        #expect(layout.frame.minY == anchor.maxY)
        #expect(layout.frame.midX == anchor.midX)
        #expect(content.minY == anchor.maxY + Metrics.anchorGap)
        #expect(content.midX == anchor.midX)
    }

    @Test("The receiver popover fits beside a top-right mini player without clipping its name")
    func receiverAtCorner() {
        let frame = self.primaryVisibleFrame
        let anchor = NSRect(x: frame.maxX - 25, y: frame.maxY - 30, width: 22, height: 22)
        let layout = Metrics.layout(anchorFrame: anchor, visibleFrame: frame, size: Metrics.receiverSize)
        #expect(layout.placement == .below)
        let content = Metrics.contentFrame(in: layout)
        #expect(content.size == Metrics.receiverSize)
        #expect(frame.contains(content))
        #expect(content.maxY < anchor.minY)
    }

    @Test("Overlay keeps the original placement when no screen is known")
    func overlayKeepsOriginalPlacementWithoutScreen() {
        let anchor = NSRect(x: -30, y: 5000, width: 22, height: 22)
        let layout = Metrics.layout(anchorFrame: anchor, visibleFrame: nil)

        #expect(layout.placement == .above)
        #expect(layout.frame.origin == NSPoint(x: anchor.midX - Metrics.hostSize.width / 2, y: anchor.maxY))
    }

    @Test("Overlay flips below the anchor near the top of the screen")
    func overlayFlipsBelowAnchorNearTop() {
        let anchor = NSRect(x: 700, y: 830, width: 22, height: 22)
        let layout = Metrics.layout(anchorFrame: anchor, visibleFrame: self.primaryVisibleFrame)
        let content = Metrics.contentFrame(in: layout)

        #expect(layout.placement == .below)
        #expect(layout.frame.maxY == anchor.minY)
        #expect(content.maxY == anchor.minY - Metrics.anchorGap)
        #expect(content.midX == anchor.midX)
        #expect(self.primaryVisibleFrame.contains(content))
    }

    @Test("Overlay flips exactly when the room above runs out")
    func overlayFlipsExactlyWhenRoomAboveRunsOut() {
        let requiredRoom = Metrics.contentSize.height + Metrics.anchorGap + Metrics.screenEdgeInset
        let fitting = NSRect(
            x: 700,
            y: self.primaryVisibleFrame.maxY - requiredRoom - 22,
            width: 22,
            height: 22
        )
        let tooHigh = fitting.offsetBy(dx: 0, dy: 1)

        #expect(Metrics.placement(anchorFrame: fitting, visibleFrame: self.primaryVisibleFrame) == .above)
        #expect(Metrics.placement(anchorFrame: tooHigh, visibleFrame: self.primaryVisibleFrame) == .below)
    }

    @Test("Overlay stays inside a secondary display near its top right corner")
    func overlayStaysInsideSecondaryDisplayNearTopRightCorner() {
        let anchor = NSRect(
            x: self.secondaryVisibleFrame.maxX - 30,
            y: self.secondaryVisibleFrame.maxY - 40,
            width: 22,
            height: 22
        )
        let layout = Metrics.layout(anchorFrame: anchor, visibleFrame: self.secondaryVisibleFrame)
        let content = Metrics.contentFrame(in: layout)

        #expect(layout.placement == .below)
        #expect(content.maxX == self.secondaryVisibleFrame.maxX - Metrics.screenEdgeInset)
        #expect(content.maxY == anchor.minY - Metrics.anchorGap)
        #expect(self.secondaryVisibleFrame.contains(content))
    }

    @Test("Overlay clamps horizontally at both screen edges")
    func overlayClampsHorizontallyAtBothScreenEdges() {
        let leftAnchor = NSRect(x: self.secondaryVisibleFrame.minX + 2, y: 600, width: 22, height: 22)
        let rightAnchor = NSRect(x: self.secondaryVisibleFrame.maxX - 24, y: 600, width: 22, height: 22)

        let left = Metrics.contentFrame(
            in: Metrics.layout(anchorFrame: leftAnchor, visibleFrame: self.secondaryVisibleFrame)
        )
        let right = Metrics.contentFrame(
            in: Metrics.layout(anchorFrame: rightAnchor, visibleFrame: self.secondaryVisibleFrame)
        )

        #expect(left.minX == self.secondaryVisibleFrame.minX + Metrics.screenEdgeInset)
        #expect(right.maxX == self.secondaryVisibleFrame.maxX - Metrics.screenEdgeInset)
    }

    @Test("Overlay stays on screen when neither side has enough room")
    func overlayStaysOnScreenWhenNeitherSideHasRoom() {
        let visibleFrame = NSRect(x: 0, y: 0, width: 800, height: 240)
        let upperAnchor = NSRect(x: 400, y: 150, width: 22, height: 22)
        let lowerAnchor = NSRect(x: 400, y: 60, width: 22, height: 22)

        let below = Metrics.layout(anchorFrame: upperAnchor, visibleFrame: visibleFrame)
        let above = Metrics.layout(anchorFrame: lowerAnchor, visibleFrame: visibleFrame)

        #expect(below.placement == .below)
        #expect(above.placement == .above)
        #expect(visibleFrame.contains(Metrics.contentFrame(in: below)))
        #expect(visibleFrame.contains(Metrics.contentFrame(in: above)))
    }

    @Test("Host outsets mirror when the overlay flips")
    func hostOutsetsMirrorWhenOverlayFlips() {
        #expect(Metrics.topOutset(for: .above) == Metrics.shadowOutset)
        #expect(Metrics.bottomOutset(for: .above) == Metrics.anchorGap)
        #expect(Metrics.topOutset(for: .below) == Metrics.anchorGap)
        #expect(Metrics.bottomOutset(for: .below) == Metrics.shadowOutset)
    }

    @Test("Visible frame comes from the screen under the anchor")
    func visibleFrameComesFromScreenUnderAnchor() {
        let primaryFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let screens = [
            (frame: primaryFrame, visibleFrame: self.primaryVisibleFrame),
            (frame: self.secondaryFrame, visibleFrame: self.secondaryVisibleFrame),
        ]
        let fallback = NSRect(x: 1, y: 2, width: 3, height: 4)

        #expect(Metrics.visibleFrame(
            containing: NSPoint(x: 3000, y: 1300),
            screens: screens,
            fallback: fallback
        ) == self.secondaryVisibleFrame)
        #expect(Metrics.visibleFrame(
            containing: NSPoint(x: 100, y: 100),
            screens: screens,
            fallback: fallback
        ) == self.primaryVisibleFrame)
        #expect(Metrics.visibleFrame(
            containing: NSPoint(x: -500, y: -500),
            screens: screens,
            fallback: fallback
        ) == fallback)
        #expect(Metrics.visibleFrame(containing: .zero, screens: [], fallback: nil) == nil)
    }

    @Test("Overlay panel joins all Spaces only when its parent does")
    func overlayPanelJoinsAllSpacesOnlyWhenParentDoes() {
        typealias Policy = PlayerBarVolumeOverlayWindowPolicy

        #expect(Policy.collectionBehavior(parent: nil) == [.fullScreenAuxiliary, .transient])
        #expect(Policy.collectionBehavior(parent: [.fullScreenPrimary]) == [.fullScreenAuxiliary, .transient])
        #expect(
            Policy.collectionBehavior(parent: [.canJoinAllSpaces, .fullScreenAuxiliary])
                == [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        )
    }

    @Test("Overlay panel matches the level and Spaces behavior of its parent window")
    func overlayPanelMatchesParentWindow() {
        let parentWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 184),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        parentWindow.isReleasedWhenClosed = false
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Metrics.hostSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isReleasedWhenClosed = false
        defer {
            panel.close()
            parentWindow.close()
        }

        parentWindow.level = .floating
        parentWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        PlayerBarVolumeOverlayWindowPolicy.match(parentWindow, on: panel)

        #expect(panel.level == .floating)
        #expect(panel.collectionBehavior == [.canJoinAllSpaces, .fullScreenAuxiliary, .transient])

        parentWindow.level = .normal
        parentWindow.collectionBehavior = []
        PlayerBarVolumeOverlayWindowPolicy.match(parentWindow, on: panel)

        #expect(panel.level == .normal)
        #expect(panel.collectionBehavior == [.fullScreenAuxiliary, .transient])
    }

    @Test("Only a plain Escape key press dismisses the overlay")
    func onlyPlainEscapeDismissesOverlay() {
        typealias Policy = PlayerBarVolumeOverlayWindowPolicy

        #expect(Policy.isDismissKey(keyCode: 53, modifierFlags: []))
        #expect(Policy.isDismissKey(keyCode: 53, modifierFlags: [.capsLock, .numericPad]))
        #expect(!Policy.isDismissKey(keyCode: 53, modifierFlags: [.command]))
        #expect(!Policy.isDismissKey(keyCode: 53, modifierFlags: [.option, .command]))
        #expect(!Policy.isDismissKey(keyCode: 36, modifierFlags: []))
    }
}
