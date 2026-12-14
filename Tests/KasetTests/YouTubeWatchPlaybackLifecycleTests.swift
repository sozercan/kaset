import Testing
@testable import Kaset

@Suite("YouTube watch playback lifecycle", .serialized)
@MainActor
struct YouTubeWatchPlaybackLifecycleTests {
    private let controller = MockYouTubeWatchPlaybackController()
    private let player: YouTubePlayerService
    private let video = MockYouTubeClient.makeVideo(videoId: "video-a")

    init() {
        self.player = YouTubePlayerService(
            playbackController: self.controller,
            shouldPopOutOnNavigateAway: { true }
        )
    }

    @Test("A timestamped link starts once and the watch page adopts the load")
    func timestampedLink() {
        YouTubeWatchPlaybackLifecycle.openLink(
            .init(video: self.video, startAt: 90), player: self.player, usesCookieFreeDataStore: true
        )
        self.present()
        #expect(self.controller.loads.map(\.resumeAt) == [90])
        self.player.playback.update(playbackSample(self.video.videoId, progress: 90))

        YouTubeWatchPlaybackLifecycle.openLink(
            .init(video: self.video, startAt: 12), player: self.player, usesCookieFreeDataStore: true
        )
        #expect(self.controller.loads.count == 1)
        #expect(self.player.playback.pendingSeek == 12)
    }

    @Test("A link at or past the end leaves the current video paused", arguments: [100.0, 120.0])
    func linkAtEnd(startAt: Double) {
        self.player.play(video: self.video)
        self.player.playback.update(playbackSample(self.video.videoId, progress: 90))
        self.controller.clearLog()

        YouTubeWatchPlaybackLifecycle.openLink(
            .init(video: self.video, startAt: startAt), player: self.player, usesCookieFreeDataStore: false
        )

        #expect(self.player.watchConclusion != nil)
        #expect(self.controller.log == ["cancelSeek", "seek(99.5)", "pause"])
    }

    @Test("A link before the end resumes a video that has concluded")
    func linkBeforeEnd() {
        self.player.play(video: self.video)
        self.player.playback.update(playbackSample(self.video.videoId, progress: 90))
        self.player.seek(to: 100)
        self.controller.clearLog()

        YouTubeWatchPlaybackLifecycle.openLink(
            .init(video: self.video, startAt: 30), player: self.player, usesCookieFreeDataStore: false
        )

        #expect(self.controller.log == ["recoverySeek(30.0,video-a)", "play"])
    }

    @Test("A newer link supersedes a loading offset without losing the queue")
    func replacePendingOffset() {
        self.player.play(video: self.video, startAt: 30)
        let next = MockYouTubeClient.makeVideo(videoId: "video-b")
        self.player.setUpNext([next])

        YouTubeWatchPlaybackLifecycle.openLink(
            .init(video: self.video, startAt: 45), player: self.player, usesCookieFreeDataStore: false
        )

        #expect(self.controller.loads.last?.resumeAt == 45)
        #expect(self.player.upNext == [next])
    }

    @Test("Initial presentation starts a new video inline")
    func initialPresentationStartsInline() {
        self.present()

        #expect(self.player.currentVideo?.videoId == self.video.videoId)
        #expect(self.player.surfaceLocation == .inline)
        #expect(self.player.activeInlineVideoId == self.video.videoId)
        #expect(self.controller.loads.map(\.videoId) == [self.video.videoId])
    }

    @Test("Initial presentation adopts and docks the matching floating video")
    func initialPresentationAdoptsMatchingFloatingVideo() {
        self.player.play(video: self.video)
        self.player.popOutToWindow()

        self.present()

        #expect(self.player.surfaceLocation == .inline)
        #expect(self.player.activeInlineVideoId == self.video.videoId)
        #expect(self.controller.loads.map(\.videoId) == [self.video.videoId])
    }

    @Test("Account-scope refresh preserves a user-controlled floating surface")
    func accountScopeRefreshPreservesFloatingSurface() {
        let related = MockYouTubeClient.makeVideo(videoId: "video-b")
        let chapter = Self.chapter(videoId: self.video.videoId, title: "Chapter")
        self.player.play(video: self.video)
        self.player.activeInlineVideoId = self.video.videoId
        self.player.popOutToWindow()

        YouTubeWatchPlaybackLifecycle.synchronizeLoadedData(
            videoId: self.video.videoId,
            player: self.player,
            data: WatchNextData(related: [related], chapters: [chapter])
        )

        #expect(self.player.surfaceLocation == .floating)
        #expect(self.player.currentVideo?.videoId == self.video.videoId)
        #expect(self.player.upNext.map(\.videoId) == [related.videoId])
        #expect(self.player.options.chapters == [chapter])
        #expect(self.controller.loads.map(\.videoId) == [self.video.videoId])
    }

    @Test("Account-scope refresh cannot overwrite another video's companion data")
    func accountScopeRefreshDoesNotOverwriteAnotherVideo() {
        let existingRelated = MockYouTubeClient.makeVideo(videoId: "video-b")
        let existingChapter = Self.chapter(videoId: self.video.videoId, title: "Existing")
        self.player.play(video: self.video)
        self.player.setUpNext([existingRelated])
        self.player.options.setChapters([existingChapter])
        self.player.popOutToWindow()

        YouTubeWatchPlaybackLifecycle.synchronizeLoadedData(
            videoId: "other-video",
            player: self.player,
            data: WatchNextData(
                related: [MockYouTubeClient.makeVideo(videoId: "video-c")],
                chapters: [Self.chapter(videoId: "other-video", title: "Replacement")]
            )
        )

        #expect(self.player.surfaceLocation == .floating)
        #expect(self.player.upNext.map(\.videoId) == [existingRelated.videoId])
        #expect(self.player.options.chapters == [existingChapter])
        #expect(self.controller.loads.map(\.videoId) == [self.video.videoId])
    }

    private func present() {
        YouTubeWatchPlaybackLifecycle.presentSurface(
            video: self.video,
            player: self.player,
            usesCookieFreeDataStore: false,
            data: .empty
        )
    }

    private static func chapter(videoId: String, title: String) -> YouTubeChapter {
        YouTubeChapter(
            videoId: videoId,
            title: title,
            startTime: 10,
            endTime: 20,
            timeText: "0:10",
            thumbnailURL: nil
        )
    }
}
