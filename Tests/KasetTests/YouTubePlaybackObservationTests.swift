import Foundation
import Observation
import Testing
@testable import Kaset

@Suite("YouTube playback observation", .serialized, .tags(.service), .timeLimit(.minutes(1)))
@MainActor
struct YouTubePlaybackObservationTests {
    private let controller = MockYouTubeWatchPlaybackController()
    private let sut: YouTubePlayerService

    init() {
        self.sut = YouTubePlayerService(
            playbackController: self.controller,
            shouldPopOutOnNavigateAway: { true },
            playbackLoadingTimeout: .milliseconds(50)
        )
    }

    private var playback: YouTubeVideoPlayback {
        self.sut.playback
    }

    @Test("Steady-state 1 Hz progress ticks only trigger observation for progress")
    func steadyStateProgressTicksOnlyNotifyProgress() {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        self.playback.update(playbackSample("a", playing: true, progress: 10, duration: 100))

        let intentChanges = LockedCounter()
        let isPlayingChanges = LockedCounter()
        let durationChanges = LockedCounter()
        let adChanges = LockedCounter()
        let isLiveChanges = LockedCounter()
        let videoChanges = LockedCounter()
        let progressChanges = LockedCounter()

        for tick in 1 ... 5 {
            withObservationTracking { _ = self.playback.intent } onChange: { intentChanges.increment() }
            withObservationTracking { _ = self.playback.isPlaying } onChange: { isPlayingChanges.increment() }
            withObservationTracking { _ = self.playback.duration } onChange: { durationChanges.increment() }
            withObservationTracking { _ = self.playback.isShowingAd } onChange: { adChanges.increment() }
            withObservationTracking { _ = self.playback.isLive } onChange: { isLiveChanges.increment() }
            withObservationTracking { _ = self.playback.video } onChange: { videoChanges.increment() }
            withObservationTracking { _ = self.playback.progress } onChange: { progressChanges.increment() }

            self.playback.update(playbackSample("a", playing: true, progress: 10 + Double(tick), duration: 100))
        }

        #expect(progressChanges.count == 5)
        #expect(intentChanges.isEmpty)
        #expect(isPlayingChanges.isEmpty)
        #expect(durationChanges.isEmpty)
        #expect(adChanges.isEmpty)
        #expect(isLiveChanges.isEmpty)
        #expect(videoChanges.isEmpty)

        withObservationTracking { _ = self.playback.progress } onChange: { progressChanges.increment() }
        self.playback.update(playbackSample("a", playing: true, progress: 15, duration: 100))
        #expect(progressChanges.count == 5)
    }

    @Test("Steady-state live stream ticks do not re-emit isLive or video mutations")
    func steadyStateLiveStreamTicksDoNotNotifyVideoOrIsLive() {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "live-1"))
        self.playback.update(playbackSample("live-1", progress: 10, configure: { $0.isLive = true }))
        #expect(self.playback.isLive)
        #expect(self.playback.video?.isLive == true)

        let isLiveChanges = LockedCounter()
        let videoChanges = LockedCounter()
        let progressChanges = LockedCounter()

        for tick in 1 ... 3 {
            withObservationTracking { _ = self.playback.isLive } onChange: { isLiveChanges.increment() }
            withObservationTracking { _ = self.playback.video } onChange: { videoChanges.increment() }
            withObservationTracking { _ = self.playback.progress } onChange: { progressChanges.increment() }

            self.playback.update(playbackSample("live-1", progress: 10 + Double(tick), configure: { $0.isLive = true }))
        }

        #expect(progressChanges.count == 3)
        #expect(isLiveChanges.isEmpty)
        #expect(videoChanges.isEmpty)
    }

    @Test("Actual playback state transitions still emit observation callbacks")
    func actualStateTransitionsStillNotify() {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        self.playback.update(playbackSample("a", playing: true, progress: 10, duration: 100))

        let durationChanges = LockedCounter()
        let adChanges = LockedCounter()
        let isPlayingChanges = LockedCounter()

        withObservationTracking { _ = self.playback.duration } onChange: { durationChanges.increment() }
        withObservationTracking { _ = self.playback.isShowingAd } onChange: { adChanges.increment() }
        withObservationTracking { _ = self.playback.isPlaying } onChange: { isPlayingChanges.increment() }

        self.playback.update(playbackSample("a", playing: false, progress: 11, duration: 120, configure: { $0.isAd = true }))

        #expect(durationChanges.count == 1)
        #expect(adChanges.count == 1)
        #expect(isPlayingChanges.count == 1)
    }

    private struct AmbientObservationCase {
        let style: AmbientBackdropStyle
        let reduceMotion: Bool
        let lowPowerMode: Bool
    }

    @Test("Ambient backdrop does not observe progress when live mode is off or reduced motion is active")
    func ambientBackdropSkipsProgressObservationWhenNotLive() {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        self.playback.update(playbackSample("a", playing: true, progress: 25, duration: 100))

        let disabledCases = [
            AmbientObservationCase(style: .off, reduceMotion: false, lowPowerMode: false),
            AmbientObservationCase(style: .soft, reduceMotion: false, lowPowerMode: false),
            AmbientObservationCase(style: .glow, reduceMotion: false, lowPowerMode: false),
            AmbientObservationCase(style: .live, reduceMotion: true, lowPowerMode: false),
            AmbientObservationCase(style: .live, reduceMotion: false, lowPowerMode: true),
        ]

        for testCase in disabledCases {
            let observedChanges = LockedCounter()
            let fraction = withObservationTracking {
                AmbientVideoBackdrop.resolvedLiveFraction(
                    requestedStyle: testCase.style,
                    reduceMotion: testCase.reduceMotion,
                    lowPowerModeEnabled: testCase.lowPowerMode
                ) {
                    YouTubeAmbientBackdrop.liveFraction(for: "a", player: self.sut)
                }
            } onChange: {
                observedChanges.increment()
            }
            #expect(fraction == nil)
            self.playback.update(playbackSample("a", playing: true, progress: self.playback.progress + 1, duration: 100))
            #expect(observedChanges.isEmpty)
        }
    }

    @Test("Ambient backdrop observes progress when live mode is active")
    func ambientBackdropObservesProgressWhenLive() {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        self.playback.update(playbackSample("a", playing: true, progress: 25, duration: 100))

        let liveObservedChanges = LockedCounter()
        let liveFraction = withObservationTracking {
            AmbientVideoBackdrop.resolvedLiveFraction(
                requestedStyle: .live,
                reduceMotion: false,
                lowPowerModeEnabled: false
            ) {
                YouTubeAmbientBackdrop.liveFraction(for: "a", player: self.sut)
            }
        } onChange: {
            liveObservedChanges.increment()
        }
        #expect(liveFraction == 0.25)
        self.playback.update(playbackSample("a", playing: true, progress: 26, duration: 100))
        #expect(liveObservedChanges.count == 1)
    }

    @Test("Ask offset closure reads the latest playback offset on demand without observing progress upfront")
    func askOffsetClosureReadsCurrentProgressOnDemand() {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        self.playback.update(playbackSample("a", playing: true, progress: 12.5, duration: 100))

        let rootObservedChanges = LockedCounter()
        let offsetProvider: () -> Int64 = withObservationTracking {
            {
                guard self.sut.currentVideo?.videoId == "a" else { return 0 }
                return YouTubeAskPlayerOffset.milliseconds(for: self.sut.progress)
            }
        } onChange: {
            rootObservedChanges.increment()
        }

        self.playback.update(playbackSample("a", playing: true, progress: 42.75, duration: 100))
        #expect(rootObservedChanges.isEmpty)
        #expect(offsetProvider() == 42750)
    }
}
