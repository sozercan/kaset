import Foundation
import Testing
@testable import Kaset

@Suite("YouTube inline controls visibility", .tags(.model))
struct YouTubeInlineControlsVisibilityTests {
    @Test("Controls hide during idle playback")
    func hideDuringIdlePlayback() {
        #expect(!Self.shouldShow())
    }

    @Test("Controls stay visible while paused")
    func visibleWhilePaused() {
        #expect(Self.shouldShow(isPlaying: false))
    }

    @Test("Each interaction keeps the controls visible during playback")
    func interactionsKeepControlsVisible() {
        #expect(Self.shouldShow(isRecentlyActive: true))
        #expect(Self.shouldShow(isPointerOverControls: true))
        #expect(Self.shouldShow(isControlPopupOpen: true))
    }

    @Test("VoiceOver or Tabbing with Keyboard Navigation keeps the controls reachable during playback")
    func assistiveNavigationKeepsControlsVisible() {
        #expect(Self.shouldShow(isAssistiveNavigationActive: true))
    }

    @Test("Controls region counts as visible only when its whole strip is in the scroll view")
    func controlsRegionVisibility() {
        let video = CGSize(width: 1600, height: 900)
        #expect(YouTubeInlineControlsVisibility.isControlsRegionVisible(
            videoSize: video,
            visibleBounds: CGRect(x: 0, y: -20, width: 1600, height: 1000)
        ))
        #expect(!YouTubeInlineControlsVisibility.isControlsRegionVisible(
            videoSize: video,
            visibleBounds: CGRect(x: 0, y: -20, width: 1600, height: 700)
        ))
        #expect(!YouTubeInlineControlsVisibility.isControlsRegionVisible(
            videoSize: video,
            visibleBounds: CGRect(x: 0, y: 870, width: 1600, height: 700)
        ))
        #expect(YouTubeInlineControlsVisibility.isControlsRegionVisible(
            videoSize: video,
            visibleBounds: CGRect(x: 0, y: 840, width: 1600, height: 700)
        ))
        #expect(YouTubeInlineControlsVisibility.isControlsRegionVisible(
            videoSize: video,
            visibleBounds: CGRect(x: 0, y: -20, width: 1600, height: 880),
            bottomInset: 60
        ))
        #expect(!YouTubeInlineControlsVisibility.isControlsRegionVisible(
            videoSize: video,
            visibleBounds: CGRect(x: 0, y: -20, width: 1600, height: 880)
        ))
        #expect(YouTubeInlineControlsVisibility.isControlsRegionVisible(
            videoSize: video,
            visibleBounds: nil
        ))
    }

    @Test("The whole scaled strip must be visible before moving controls onto the video", arguments: MainWindowScale.allCases)
    func scaledControlsRegion(scale: MainWindowScale) {
        let video = CGSize(width: 1600, height: 900)
        let height = scale.scaled(60)
        let visible = CGRect(x: 0, y: video.height - height, width: video.width, height: height)
        #expect(YouTubeInlineControlsVisibility.isControlsRegionVisible(videoSize: video, visibleBounds: visible, scale: scale))
        #expect(!YouTubeInlineControlsVisibility.isControlsRegionVisible(videoSize: video, visibleBounds: visible.offsetBy(dx: 0, dy: 2), scale: scale))
        let insetBounds = CGRect(x: 0, y: 0, width: video.width, height: video.height - height)
        #expect(YouTubeInlineControlsVisibility.isControlsRegionVisible(videoSize: video, visibleBounds: insetBounds, bottomInset: height, scale: scale))
    }

    private static func shouldShow(
        isPlaying: Bool = true,
        isRecentlyActive: Bool = false,
        isPointerOverControls: Bool = false,
        isControlPopupOpen: Bool = false,
        isAssistiveNavigationActive: Bool = false
    ) -> Bool {
        YouTubeInlineControlsVisibility.shouldShow(
            isPlaying: isPlaying,
            isRecentlyActive: isRecentlyActive,
            isPointerOverControls: isPointerOverControls,
            isControlPopupOpen: isControlPopupOpen,
            isAssistiveNavigationActive: isAssistiveNavigationActive
        )
    }
}
