import Foundation
import Testing
@testable import Kaset

@Suite("YouTube player bar", .tags(.model))
@MainActor
struct YouTubePlayerBarTests {
    @Test("Float on Top control appears for a windowed floating surface")
    func floatOnTopControlAppearsForWindowedFloatingSurface() {
        #expect(YouTubePlayerBar.shouldShowFloatOnTopControl(
            isDetachedWindow: true,
            surfaceLocation: .floating,
            isFullscreenOrTransitioning: false
        ))
    }

    @Test("Float on Top control stays hidden outside a windowed floating surface")
    func floatOnTopControlStaysHiddenOutsideWindowedFloatingSurface() {
        #expect(!YouTubePlayerBar.shouldShowFloatOnTopControl(
            isDetachedWindow: true,
            surfaceLocation: .none,
            isFullscreenOrTransitioning: false
        ))
        #expect(!YouTubePlayerBar.shouldShowFloatOnTopControl(
            isDetachedWindow: true,
            surfaceLocation: .inline,
            isFullscreenOrTransitioning: false
        ))
        #expect(!YouTubePlayerBar.shouldShowFloatOnTopControl(
            isDetachedWindow: true,
            surfaceLocation: .floating,
            isFullscreenOrTransitioning: true
        ))
        #expect(!YouTubePlayerBar.shouldShowFloatOnTopControl(
            isDetachedWindow: false,
            surfaceLocation: .floating,
            isFullscreenOrTransitioning: false
        ))
    }

    @Test("Float on Top control width extends the details-hiding breakpoint")
    func floatOnTopControlWidthExtendsDetailsHidingBreakpoint() {
        let standardBreakpoint = YouTubePlayerBar.hiddenVideoDetailsBreakpoint(
            showsFloatOnTopControl: false
        )
        let pinnedWindowBreakpoint = YouTubePlayerBar.hiddenVideoDetailsBreakpoint(
            showsFloatOnTopControl: true
        )

        #expect(standardBreakpoint == 614)
        #expect(pinnedWindowBreakpoint - standardBreakpoint == 34)
    }

    @Test("Options width tracks the buttons actually shown")
    func optionsWidthTracksShownButtons() {
        func width(hidden: Set<YouTubePlayerBarControl> = [], floatOnTop: Bool = false, watchLater: Bool = true) -> CGFloat {
            PlayerBarLayout.playbackOptionsWidth(visibleCount: YouTubePlayerBar.visibleOptionCount(
                hiddenControls: hidden,
                showsFloatOnTopControl: floatOnTop,
                showsWatchLaterControl: watchLater
            ))
        }

        let signedIn = width()
        #expect(signedIn == 244)
        #expect(signedIn - width(watchLater: false) == 34)
        #expect(width(floatOnTop: true) - signedIn == 34)
        #expect(width(floatOnTop: true, watchLater: false) == signedIn)
        #expect(signedIn - width(hidden: [.captions, .playbackSpeed]) == 68)
        #expect(width(hidden: [.watchLater], watchLater: true) == width(watchLater: false))
        #expect(width(hidden: Set(YouTubePlayerBarControl.options)) == 2)
    }

    @Test("Video details and the space reserved for transport controls follow the selected size", arguments: MainWindowScale.allCases)
    func scaledVideoControls(scale: MainWindowScale) {
        #expect(YouTubePlayerBar.hiddenVideoDetailsBreakpoint(showsFloatOnTopControl: false, scale: scale) == scale.scaled(614))
        #expect(YouTubePlayerBar.transportWidth(hiddenControls: [], isLive: false, scale: scale) == scale.scaled(130))
        #expect(YouTubePlayerBar.transportWidth(hiddenControls: [.seekForward], isLive: false, scale: scale) == scale.scaled(96))
        #expect(YouTubePlayerBar.transportWidth(hiddenControls: [], isLive: true, scale: scale) == scale.scaled(62))
        #expect(YouTubePlayerBar.transportWidth(hiddenControls: [.volume], isLive: true, scale: scale) == scale.scaled(28))
    }

    @Test("Narrow inline controls use the largest fitting step and respect hidden buttons")
    func narrowInlineControls() {
        let transport = YouTubePlayerBar.transportWidth(hiddenControls: [], isLive: false, scale: .standard)
        func fitted(_ width: CGFloat, visible: Int = 7, scale: MainWindowScale = .largest) -> MainWindowScale {
            YouTubePlayerBar.controlScale(
                scale, availableWidth: width,
                optionsWidth: PlayerBarLayout.playbackOptionsWidth(visibleCount: visible),
                transportWidth: transport
            )
        }

        #expect(fitted(520) == .largest)
        #expect(fitted(480) == .larger)
        #expect(fitted(479) == .large)
        #expect(fitted(480, visible: 6) == .largest)
        #expect(fitted(480, scale: .standard) == .standard)
    }

    @Test("Detached controls stay visible while the volume overlay is presented")
    func detachedControlsStayVisibleWhileVolumeOverlayIsPresented() {
        #expect(!YouTubeVideoWindowLevelPolicy.shouldShowChrome(
            isWindowHovered: false,
            isVolumeOverlayPresented: false
        ))
        #expect(YouTubeVideoWindowLevelPolicy.shouldShowChrome(
            isWindowHovered: true,
            isVolumeOverlayPresented: false
        ))
        #expect(YouTubeVideoWindowLevelPolicy.shouldShowChrome(
            isWindowHovered: false,
            isVolumeOverlayPresented: true
        ))
    }

    @Test("Chapter segments resolve explicit, next-chapter, and duration end times")
    func chapterSegmentsResolveEndTimes() throws {
        let chapters = [
            self.chapter(title: "Opening", start: 0, end: 45),
            self.chapter(title: "Main topic", start: 60),
            self.chapter(title: "Closing", start: 180),
        ]

        let segments = YouTubeChapterProgress.segments(chapters: chapters, duration: 300)
        #expect(segments.count == 3)

        let opening = try #require(segments.first)
        #expect(opening.start == 0)
        #expect(abs(opening.end - 0.15) < 0.000_001)
        #expect(opening.title == "Opening")
        #expect(opening.itemLabel == String(localized: "Chapter"))
        #expect(opening.rangeText == "0:00 – 0:45")

        let mainTopic = segments[1]
        #expect(abs(mainTopic.start - 0.2) < 0.000_001)
        #expect(abs(mainTopic.end - 0.6) < 0.000_001)
        #expect(mainTopic.title == "Main topic")
        #expect(mainTopic.itemLabel == String(localized: "Chapter"))
        #expect(mainTopic.rangeText == "1:00 – 3:00")

        let closing = try #require(segments.last)
        #expect(abs(closing.start - 0.6) < 0.000_001)
        #expect(closing.end == 1)
        #expect(closing.title == "Closing")
        #expect(closing.itemLabel == String(localized: "Chapter"))
        #expect(closing.rangeText == "3:00 – 5:00")

        #expect(segments.map(\.index) == [0, 1, 2])
        #expect(segments.allSatisfy { $0.count == 3 })
    }

    @Test("Explicit chapter ends are capped by the next chapter and video duration")
    func explicitEndsAreCapped() throws {
        let chapters = [
            self.chapter(title: "Overlaps next", start: 0, end: 180),
            self.chapter(title: "Past duration", start: 100, end: 500),
        ]

        let segments = YouTubeChapterProgress.segments(chapters: chapters, duration: 240)
        #expect(segments.count == 2)

        let first = try #require(segments.first)
        #expect(first.start == 0)
        #expect(abs(first.end - (100.0 / 240.0)) < 0.000_001)
        #expect(first.rangeText == "0:00 – 1:40")

        let second = try #require(segments.last)
        #expect(abs(second.start - (100.0 / 240.0)) < 0.000_001)
        #expect(second.end == 1)
        #expect(second.rangeText == "1:40 – 4:00")
    }

    @Test("Invalid starts and duplicate boundaries are omitted and valid spans are reindexed")
    func invalidChaptersAreOmittedAndSegmentsAreReindexed() {
        let chapters = [
            self.chapter(title: "Intro", start: 0, end: 80),
            self.chapter(title: "Recovered end", start: 80, end: 80),
            self.chapter(title: "Final", start: 180),
            self.chapter(title: "Final", start: 180),
            self.chapter(title: "Negative", start: -1, end: 20),
            self.chapter(title: "Not a number", start: .nan, end: 20),
            self.chapter(title: "Infinite", start: .infinity, end: nil),
            self.chapter(title: "At duration", start: 300, end: nil),
            self.chapter(title: "Past duration", start: 450, end: nil),
        ]

        let segments = YouTubeChapterProgress.segments(chapters: chapters, duration: 300)

        #expect(segments.count == 3)
        #expect(segments.map(\.index) == [0, 1, 2])
        #expect(segments.allSatisfy { $0.count == 3 })
        #expect(segments.map(\.title) == ["Intro", "Recovered end", "Final"])

        #expect(segments[0].start == 0)
        #expect(abs(segments[0].end - (80.0 / 300.0)) < 0.000_001)
        #expect(abs(segments[1].start - (80.0 / 300.0)) < 0.000_001)
        #expect(abs(segments[1].end - (180.0 / 300.0)) < 0.000_001)
        #expect(segments[1].rangeText == "1:20 – 3:00")
        #expect(abs(segments[2].start - (180.0 / 300.0)) < 0.000_001)
        #expect(segments[2].end == 1)
    }

    private func chapter(
        title: String,
        start: TimeInterval,
        end: TimeInterval? = nil
    ) -> YouTubeChapter {
        YouTubeChapter(
            videoId: "video-id",
            title: title,
            startTime: start,
            endTime: end,
            timeText: nil,
            thumbnailURL: nil
        )
    }
}
