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

    @Test("Floating playback stops Live sampling and leaves the watch page on its own artwork")
    func floatingColors() async {
        let next = MockYouTubeClient.makeVideo(videoId: "video-b")
        self.present()
        self.player.playback.update(playbackSample(self.video.videoId))
        self.player.setUpNext([next])
        #expect(self.player.liveColorVideoId == self.video.videoId)

        self.player.popOutToWindow()
        #expect(self.player.liveColorVideoId == nil)
        self.player.dockInline()
        #expect(self.player.liveColorVideoId == self.video.videoId)
        self.player.popOutToWindow()
        await self.player.skipForward()
        #expect(self.player.currentVideo == next)
        #expect(self.player.colorArtwork == self.video.colorArtwork)

        self.player.inlineSurfaceWillDisappear(videoId: self.video.videoId)
        #expect(self.player.colorArtwork == next.colorArtwork)
    }

    @Test("Account-scope refresh preserves a user-controlled floating surface")
    func accountScopeRefreshPreservesFloatingSurface() {
        let related = MockYouTubeClient.makeVideo(videoId: "video-b")
        let chapter = Self.chapter(videoId: self.video.videoId, title: "Chapter")
        self.player.play(video: self.video)
        self.player.activeInlineVideo = self.video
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
