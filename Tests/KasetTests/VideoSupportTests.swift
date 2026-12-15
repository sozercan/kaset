import AppKit
import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct VideoSupportTests {
    var playerService: PlayerService

    init() {
        UserDefaults.standard.removeObject(forKey: "playerVolume")
        UserDefaults.standard.removeObject(forKey: "playerVolumeBeforeMute")
        self.playerService = PlayerService()
    }

    @Test("updateVideoAvailability sets hasVideo correctly")
    func updateVideoAvailabilitySetsHasVideo() {
        #expect(self.playerService.currentTrackHasVideo == false)

        self.playerService.updateVideoAvailability(hasVideo: true)
        #expect(self.playerService.currentTrackHasVideo == true)

        self.playerService.updateVideoAvailability(hasVideo: false)
        #expect(self.playerService.currentTrackHasVideo == false)
    }

    @Test("showVideo stays open even when hasVideo becomes false")
    func showVideoStaysOpenWhenHasVideoChanges() {
        self.playerService.updateVideoAvailability(hasVideo: true)
        self.playerService.showVideo = true
        #expect(self.playerService.showVideo == true)

        self.playerService.updateVideoAvailability(hasVideo: false)
        #expect(self.playerService.showVideo == true, "Video window should NOT auto-close based on hasVideo")
    }

    @Test("showVideo can be enabled even when hasVideo is false")
    func showVideoCanBeEnabledWhenNoVideo() {
        #expect(self.playerService.currentTrackHasVideo == false)
        self.playerService.showVideo = true
        #expect(self.playerService.showVideo == true, "showVideo should be allowed even if hasVideo is false")
    }

    @Test("showVideo stays open when changing to another video track")
    func showVideoStaysOpenForVideoTrack() {
        self.playerService.updateVideoAvailability(hasVideo: true)
        self.playerService.showVideo = true
        #expect(self.playerService.showVideo == true)

        self.playerService.updateVideoAvailability(hasVideo: true)
        #expect(self.playerService.showVideo == true, "Video window should stay open")
    }
}

@Suite(.tags(.service))
struct YouTubeVideoWindowFullscreenIntentStateTests {
    @Test("Failed fullscreen entry clears return-inline intent")
    func failureClearsReturnInlineIntent() {
        var state = YouTubeVideoWindowFullscreenIntentState()
        state.requestReturnInlineOnExit()

        state.cancelReturnInlineOnExit()

        let shouldReturn = state.consumeReturnInlineOnExit()
        #expect(!shouldReturn)
    }

    @Test("Return-inline intent is consumed once on fullscreen exit")
    func returnInlineIntentIsOneShot() {
        var state = YouTubeVideoWindowFullscreenIntentState()
        state.requestReturnInlineOnExit()

        let firstExit = state.consumeReturnInlineOnExit()
        let secondExit = state.consumeReturnInlineOnExit()
        #expect(firstExit)
        #expect(!secondExit)
    }
}

@Suite(.tags(.service))
struct YouTubeVideoWindowFrameAutosaveStateTests {
    private let autosaveName = "KasetYouTubeVideoWindow"

    @Test("Failed fullscreen entry restores frame autosaving")
    func failedEntryRestoresFrameAutosaving() {
        var state = YouTubeVideoWindowFrameAutosaveState(restorableName: self.autosaveName)

        state.handle(.willEnterFullScreen)
        #expect(state.currentName.isEmpty)

        state.handle(.didFailToEnterFullScreen)
        #expect(state.currentName == self.autosaveName)
    }

    @Test("Fullscreen exit restores frame autosaving")
    func exitRestoresFrameAutosaving() {
        var state = YouTubeVideoWindowFrameAutosaveState(restorableName: self.autosaveName)

        state.handle(.willEnterFullScreen)
        state.handle(.didExitFullScreen)

        #expect(state.currentName == self.autosaveName)
    }
}

@Suite(.tags(.service))
@MainActor
struct YouTubeVideoWindowResizeGuardTests {
    private let floor = NSSize(width: 512, height: 288)

    @Test("Width-driven resize snaps height to 16:9 (default)")
    func widthDrivenSnapsHeight() {
        let result = YouTubeVideoWindowResizeGuard.normalizedContentSize(
            for: NSSize(width: 800, height: 999),
            minContentSize: self.floor
        )
        #expect(result == NSSize(width: 800, height: 450))
    }

    @Test("Floor is enforced on both axes")
    func floorEnforced() {
        let result = YouTubeVideoWindowResizeGuard.normalizedContentSize(
            for: NSSize(width: 100, height: 100),
            minContentSize: self.floor
        )
        #expect(result == self.floor)
    }

    @Test("Vertical-edge drag follows the proposed height")
    func heightDrivenFollowsHeight() {
        let result = YouTubeVideoWindowResizeGuard.normalizedContentSize(
            for: NSSize(width: 800, height: 700),
            minContentSize: self.floor,
            current: NSSize(width: 800, height: 450)
        )
        #expect(result.height == 700)
        #expect(result.width == 1244)
    }

    @Test("Horizontal-edge drag still follows the proposed width")
    func widthDrivenWithCurrent() {
        let result = YouTubeVideoWindowResizeGuard.normalizedContentSize(
            for: NSSize(width: 1000, height: 450),
            minContentSize: self.floor,
            current: NSSize(width: 800, height: 450)
        )
        #expect(result.width == 1000)
        #expect(result.height == 563)
    }

    @Test("Failed full screen exit reaches the controller until invalidated")
    func failedExitForwardsUntilInvalidated() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        var failedExits = 0
        let resizeGuard = YouTubeVideoWindowResizeGuard(
            minContentSize: self.floor,
            onDidFailToExitFullScreen: { _ in failedExits += 1 }
        )

        resizeGuard.windowDidFailToExitFullScreen(window)
        resizeGuard.invalidate()
        resizeGuard.windowDidFailToExitFullScreen(window)

        #expect(failedExits == 1)
    }
}
