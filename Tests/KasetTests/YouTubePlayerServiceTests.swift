import Foundation
import Testing
@testable import Kaset

@MainActor
func playbackSample(
    _ videoId: String?,
    playing: Bool = true,
    progress: Double = 10,
    duration: Double = 100,
    ready: Bool = true,
    configure: ((inout YouTubePlaybackUpdate) -> Void)? = nil
) -> YouTubePlaybackUpdate {
    var update = YouTubePlaybackUpdate(
        isPlaying: playing,
        progress: progress,
        duration: duration,
        hasReadyMedia: ready,
        videoId: videoId,
        boundVideoId: videoId
    )
    configure?(&update)
    return update
}

@Suite("YouTubePlayerService", .serialized, .tags(.service), .timeLimit(.minutes(1)))
@MainActor
struct YouTubePlayerServiceTests {
    private let controller = MockYouTubeWatchPlaybackController()
    private let client = MockYouTubeClient()
    private let popsOut = MutableBox(true)
    private let sut: YouTubePlayerService

    init() {
        let popsOut = self.popsOut
        self.sut = YouTubePlayerService(playbackController: self.controller, shouldPopOutOnNavigateAway: { popsOut.value })
        self.sut.youtubeClient = self.client
    }

    private func video(_ id: String, isShort: Bool = false) -> YouTubeVideo {
        MockYouTubeClient.makeVideo(videoId: id, isShort: isShort)
    }

    private func playLive(_ id: String) {
        self.sut.play(video: .init(self.video(id)))
        self.sut.playback.update(playbackSample(id))
    }

    @Test("Play loads the video inline, signals the arbiter, and finishes loading on ready media")
    func playLoadsInline() {
        var starts = 0
        self.sut.playbackWillStart = { starts += 1 }
        self.sut.play(video: .init(self.video("a")))

        #expect(self.sut.surfaceLocation == .inline)
        #expect(self.sut.isPlaybackLoading)
        #expect(self.controller.loads.map(\.videoId) == ["a"])
        #expect(starts == 1)

        self.sut.playback.update(playbackSample("a"))
        #expect(!self.sut.isPlaybackLoading)
        #expect(self.sut.isPlaying)
        #expect(self.sut.progress == 10)
        #expect(starts == 2)
    }

    @Test("Replaying the live video reuses its document unless a start position is requested")
    func playReusesDocument() {
        self.playLive("a")
        self.sut.play(video: .init(self.video("a")))
        #expect(self.controller.loads.count == 1)

        self.sut.play(video: .init(self.video("a")), startAt: 42)
        self.sut.play(video: .init(self.video("a")), startAt: .infinity)
        #expect(self.controller.loads.map(\.resumeAt) == [nil, 42])
    }

    @Test("Replaying the paused live video resumes it in place and keeps its position")
    func replayResumesPausedVideo() {
        self.playLive("a")
        self.sut.pause()
        self.sut.playback.update(playbackSample("a", playing: false, progress: 30))
        self.controller.clearLog()
        var starts = 0
        self.sut.playbackWillStart = { starts += 1 }

        self.sut.play(video: .init(self.video("a")))

        #expect(starts == 1)
        #expect(self.controller.loads.count == 1)
        #expect(self.controller.count("play") == 1)
        #expect(self.sut.progress == 30)
        #expect(!self.sut.isPlaybackLoading)
        #expect(self.sut.playback.resumePoint == 30)
    }

    @Test("Inline disappearance pops out while playing, stops while paused, and ignores other owners")
    func inlineDisappearance() {
        self.playLive("a")
        self.sut.activeInlineVideo = .init(self.video("a"))
        self.sut.inlineSurfaceWillDisappear(videoId: "other")
        #expect(self.sut.activeInlineVideoId == "a")

        self.sut.inlineSurfaceWillDisappear(videoId: "a")
        #expect(self.sut.surfaceLocation == .floating)

        self.sut.dockInline()
        self.sut.activeInlineVideo = .init(self.video("a"))
        self.popsOut.value = false
        self.sut.inlineSurfaceWillDisappear(videoId: "a")
        #expect(self.sut.currentVideo == nil)
        #expect(self.sut.surfaceLocation == YouTubePlayerService.SurfaceLocation.none)
        #expect(self.controller.count("tearDown") == 1)
    }

    @Test("A source switch pauses the docked video in place instead of popping out")
    func sourceSwitchPausesInPlace() {
        self.playLive("a")
        self.sut.activeInlineVideo = .init(self.video("a"))
        self.sut.prepareForSourceSwitch()
        self.sut.inlineSurfaceWillDisappear(videoId: "a")

        #expect(self.sut.surfaceLocation == .inline)
        #expect(self.sut.currentVideo?.videoId == "a")
        #expect(self.controller.count("pause") == 1)
    }

    @Test("Pop-in requests only come from the floating window")
    func popInRequest() {
        self.playLive("a")
        self.sut.requestPopIn()
        #expect(self.sut.popInRequest == nil)
        self.sut.popOutToWindow()
        self.sut.requestPopIn()
        #expect(self.sut.popInRequest?.videoId == "a")
        self.sut.consumePopInRequest()
        #expect(self.sut.popInRequest == nil)
    }

    @Test("Stopping signals watch activity only when progress accrued")
    func stopSignalsWatch() {
        self.sut.play(video: .init(self.video("a")))
        let activity = self.sut.watchActivity
        self.sut.stop()
        #expect(self.sut.watchConclusion == nil)
        #expect(self.sut.watchActivity == activity)

        self.playLive("b")
        self.sut.stop()
        #expect(self.sut.watchConclusion != nil)
        #expect(self.sut.watchActivity != activity)
    }

    @Test("Skip forward plays up next, records history, and skip backward returns to it")
    func skipThroughQueue() async {
        self.playLive("a")
        self.sut.setUpNext([self.video("a"), self.video("short", isShort: true), self.video("b")])
        #expect(self.sut.upNext.map(\.videoId) == ["b"])

        await self.sut.skipForward()
        #expect(self.sut.currentVideo?.videoId == "b")
        #expect(self.sut.skipNavigationRequest?.videoId == "b")
        #expect(self.sut.watchConclusion != nil)

        self.sut.skipBackward()
        #expect(self.sut.currentVideo?.videoId == "a")
        self.sut.skipBackward()
        #expect(self.controller.log.last == "recoverySeek(0.0,a)")
    }

    @Test("Skip forward fetches related videos lazily and keeps a floating surface")
    func skipFetchesRelated() async {
        self.client.watchNextData.related = [self.video("s", isShort: true), self.video("r")]
        self.playLive("a")
        self.sut.popOutToWindow()
        await self.sut.skipForward()

        #expect(self.sut.currentVideo?.videoId == "r")
        #expect(self.sut.surfaceLocation == .floating)
        #expect(self.sut.skipNavigationRequest == nil)
    }

    @Test("A newer intent cancels a pending related-video lookup")
    func newerIntentCancelsLookup() async {
        self.client.watchNextData.related = [self.video("r")]
        let gate = AsyncGate()
        self.client.beforeWatchNextReturn = { _ in await gate.wait() }
        self.playLive("a")
        let skip = Task { await self.sut.skipForward() }
        while self.client.getWatchNextCallCount == 0 {
            await Task.yield()
        }
        self.sut.pause()
        await gate.open()
        await skip.value

        #expect(self.sut.currentVideo?.videoId == "a")
    }

    @Test("Remote commands older than the latest native intent are rejected")
    func remoteAdmission() {
        self.playLive("a")
        let now = YouTubeIntentClock.nowMilliseconds
        self.sut.pause()
        self.sut.handleRemoteResume(issuedAtMilliseconds: now - 1000)
        #expect(self.controller.count("play") == 0)

        self.sut.handleRemoteResume(issuedAtMilliseconds: now + 1000)
        self.sut.handleRemoteResume(issuedAtMilliseconds: now + 1000)
        #expect(self.controller.count("play") == 2)

        self.sut.handleRemoteSeek(to: 20, issuedAtMilliseconds: now + 60000)
        #expect(!self.controller.log.contains("recoverySeek(20.0,a)"))
    }

    @Test("Volume and playback rate forward to the controller and the rate clamps")
    func volumeAndRate() {
        self.sut.volume = 0.4
        self.sut.volume = 0.4
        self.sut.selectPlaybackRate(9)
        #expect(self.controller.volumes == [0.4])
        #expect(self.controller.playbackRates == [2])
        #expect(YouTubeVideoOptions.playbackRateDisplayName(1.5, locale: Locale(identifier: "en_US")) == "1.5×")
    }

    @Test("Ratings and Watch Later go through the client, roll back on failure, and reset per video")
    func ratingsAndWatchLater() async {
        self.playLive("a")
        await self.sut.options.toggleLike()
        await self.sut.options.toggleWatchLater()
        #expect(self.sut.options.rating == .like)
        #expect(self.sut.options.isInWatchLater)
        #expect(self.client.calls == ["rate(a,like)", "watchLater(true,a)"])

        self.client.error = URLError(.notConnectedToInternet)
        await self.sut.options.toggleDislike()
        #expect(self.sut.options.rating == .like)

        self.playLive("b")
        #expect(self.sut.options.rating == .none)
        #expect(!self.sut.options.isInWatchLater)
    }

    @Test("Chapters keep only the current video's markers")
    func chaptersFilter() {
        self.playLive("a")
        self.sut.options.setChapters([
            YouTubeChapter(videoId: nil, title: "Intro", startTime: 0),
            YouTubeChapter(videoId: "b", title: "Other", startTime: 5),
        ])
        #expect(self.sut.options.chapters.map(\.title) == ["Intro"])
    }

    @Test("Media options load once per playing video, retry until complete, and append Auto")
    func mediaOptionsLoad() async throws {
        let track = YouTubeAudioTrack(id: "en", displayName: "English", isOriginal: true, isAutoDubbed: false)
        self.controller.replies = [
            YouTubeMediaOptions(qualityLevels: ["hd720"]),
            YouTubeMediaOptions(
                captionTracks: [YouTubeCaptionTrack(languageCode: "en", displayName: "English")],
                qualityLevels: ["hd720", "auto"],
                audioTracks: [track],
                activeAudioTrackID: "en"
            ),
        ]
        self.playLive("a")
        self.sut.playback.update(playbackSample("a", playing: true, configure: { $0.isAd = true }))
        try await waitUntil { self.sut.options.media.audioTracks == [track] }

        #expect(self.controller.count("mediaOptions") == 2)
        #expect(self.sut.options.media.qualityLevels == ["hd720", "auto"])
        self.sut.playback.update(playbackSample("a"))
        #expect(self.controller.count("mediaOptions") == 2)
    }

    @Test("Option selections forward and audio changes are ignored during ads")
    func optionSelections() async throws {
        self.controller.options = YouTubeMediaOptions(
            captionTracks: [YouTubeCaptionTrack(languageCode: "en", displayName: "English")],
            audioTracks: [
                YouTubeAudioTrack(id: "en", displayName: "English", isOriginal: true, isAutoDubbed: false),
                YouTubeAudioTrack(id: "ru", displayName: "Russian", isOriginal: false, isAutoDubbed: true),
            ],
            activeAudioTrackID: "en"
        )
        self.playLive("a")
        try await waitUntil { self.sut.options.media.activeAudioTrackID == "en" }
        self.sut.options.selectCaptionTrack(languageCode: nil)
        self.sut.options.selectQuality("auto")
        self.sut.options.selectQuality("hd1080")
        self.sut.playback.update(playbackSample("a", configure: { $0.isAd = true }))
        self.sut.selectAudioTrack(id: "ru")

        #expect(self.controller.selections == ["caption:off", "quality:auto", "quality:hd1080"])
        #expect(self.sut.options.media.activeAudioTrackID == "en")
        #expect(self.sut.options.userPinnedQuality == "hd1080")

        self.sut.playback.update(playbackSample("a"))
        self.sut.selectAudioTrack(id: "ru")
        #expect(self.controller.selections.last == "audio:ru")
        #expect(self.sut.options.media.activeAudioTrackID == "ru")
    }

    @Test("Storyboards are fetched once per video")
    func storyboardOncePerVideo() async {
        self.controller.storyboard = "https://i.ytimg.com/sb/a/$N.jpg?sqp=T|48#27#100#10#10#0#default#SIGH"
        self.playLive("a")
        #expect(await self.sut.options.storyboard(for: "a") != nil)
        #expect(await self.sut.options.storyboard(for: "a") != nil)
        #expect(self.controller.storyboardRequests == ["a"])
        self.playLive("b")
        #expect(await self.sut.options.storyboard(for: "a") == nil)
        #expect(await self.sut.options.storyboard(for: "b") != nil)
        #expect(self.controller.storyboardRequests == ["a", "b"])
    }
}

extension YouTubePlayerServiceTests {
    enum SkipInterruption: CaseIterable {
        case pageChange, returnBeforeConfirmation, returnAfterConfirmation, sourceSwitch, musicStarted
    }

    @Test("Profile confirmation drops a pending skip after a page change or a switch to music", arguments: SkipInterruption.allCases)
    func supersededSkip(interruption: SkipInterruption) async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let arbiter = PlaybackArbiter(playerService: harness.player, youtubePlayerService: self.sut)
        let gate = AsyncGate()
        self.client.beforeWatchNextReturn = { _ in await gate.wait() }
        self.client.watchNextData.related = [self.video("r")]
        self.sut.play(video: .init(self.video("a")), usesCookieFreeDataStore: true)
        if interruption == .sourceSwitch || interruption == .musicStarted {
            self.sut.pause()
        }
        if interruption == .musicStarted {
            self.sut.popOutToWindow()
        }
        let skip = Task { await self.sut.handleRemoteSkipForward(issuedAtMilliseconds: YouTubeIntentClock.nowMilliseconds + 100) }
        try #require(await eventually { self.client.getWatchNextCallCount == 1 })
        switch interruption {
        case .sourceSwitch: self.sut.prepareForSourceSwitch()
        case .musicStarted: arbiter.musicDidStartPlaying()
        case .pageChange: self.sut.playback.update(playbackSample("b"))
        case .returnBeforeConfirmation, .returnAfterConfirmation:
            if interruption == .returnAfterConfirmation {
                self.sut.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: false, preservingIntent: true)
            }
            self.sut.playback.update(playbackSample("b"))
            self.sut.playback.update(playbackSample("a"))
        }
        if interruption != .returnAfterConfirmation {
            self.sut.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: false, preservingIntent: true)
        }
        await gate.open()
        await skip.value

        #expect(self.client.requestedWatchNextVideoIds == ["a"])
        #expect(self.sut.currentVideo?.videoId == (interruption == .pageChange ? "b" : "a"))
        #expect(self.sut.skipNavigationRequest == nil)
        #expect(arbiter.routesMediaKeysToVideo == (interruption != .musicStarted))
    }

    @Test("Starting or skipping to another video clears the previous video's ad state")
    func startingVideoClearsAdState() {
        self.playLive("a")
        self.sut.playback.update(playbackSample("a", configure: { $0.isAd = true }))
        #expect(self.sut.isShowingAd)
        self.sut.play(video: .init(self.video("b")))
        #expect(!self.sut.isShowingAd)

        self.sut.playback.update(playbackSample("b", configure: { $0.isAd = true }))
        self.sut.skipBackward()
        #expect(self.sut.currentVideo?.videoId == "a")
        #expect(!self.sut.isShowingAd)
    }

    @Test("Playback updates turn non-finite clocks into zero", arguments: [Double.nan, .infinity, -.infinity])
    func nonFiniteClocks(value: Double) {
        let update = YouTubePlaybackUpdate(json: ["progress": .number(value), "duration": .number(value)])
        #expect(update.progress == 0 && update.duration == 0)
        #expect(YouTubePlaybackUpdate(json: ["progress": .number(12.5)]).progress == 12.5)
    }
}

@MainActor
final class MutableBox<Value> {
    var value: Value

    init(_ value: Value) {
        self.value = value
    }
}

@MainActor
func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    for _ in 0 ..< 400 where !condition() {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(condition())
}
