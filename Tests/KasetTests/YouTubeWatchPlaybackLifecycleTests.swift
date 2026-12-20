import Foundation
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

    @Test("Music pauses a replay even before the video reports ready media")
    func musicDuringReplay() throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let arbiter = PlaybackArbiter(playerService: harness.player, youtubePlayerService: self.player)
        self.player.play(video: self.video)
        self.player.playback.update(playbackSample(self.video.videoId))
        try #require(self.player.playback.end(videoId: self.video.videoId, eventIssuedAt: nil))
        self.player.playback.update(playbackSample(self.video.videoId, ready: false))
        try #require(self.player.isPlaying && !self.player.playback.intent.wantsPlayback)
        arbiter.musicDidStartPlaying()
        #expect(self.controller.count("pause") == 1)
        self.player.playback.update(playbackSample(self.video.videoId))
        #expect(!self.player.isPlaying && !arbiter.routesMediaKeysToVideo)
    }

    @Test("Refreshing the signed-in Brand profile keeps a floating video's pending skip", arguments: [false, true])
    func signedInRefresh(fallback: Bool) async throws {
        let harness = PlayerHarness()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let webKit = MockWebKitManager()
        let (_, accounts) = try await harness.verifiedPlayback(webKit: webKit, video: self.player)
        let brand = MockUserAccountData.brandAccountWithSigninURL
        UserDefaults.standard.set(brand.id, forKey: "selectedBrandId")
        let primary = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, isSelected: true, signinURL: URL(string: "https://example.com/primary"))
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: nil, accounts: [primary, brand])
        if fallback {
            webKit.switchErrors = [SessionSwitchError.timedOut]
        }
        let client = MockYouTubeClient()
        let gate = AsyncGate()
        client.beforeWatchNextReturn = { _ in await gate.wait() }
        client.watchNextData.related = [MockYouTubeClient.makeVideo(videoId: "video-b")]
        self.player.youtubeClient = client
        self.player.play(video: self.video)
        self.player.playback.update(playbackSample(self.video.videoId))
        self.player.popOutToWindow()
        let skip = Task { await self.player.skipForward() }
        try #require(await eventually { client.getWatchNextCallCount == 1 })
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(accounts.verifiedAccountId == (fallback ? primary.id : brand.id))
        #expect(self.controller.cookieFreeStores == [false, true, false])
        await gate.open()
        await skip.value
        #expect(self.player.currentVideo?.videoId == "video-b")
        #expect(client.requestedWatchNextVideoIds == [self.video.videoId])
        #expect(self.player.surfaceLocation == .floating)
    }

    @Test("An account change cancels the pending skip even when the video is already cookie-free", arguments: [false, true])
    func cookieFreeAccountChange(manual: Bool) async throws {
        let harness = PlayerHarness()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let webKit = MockWebKitManager()
        let (_, accounts) = try await harness.verifiedPlayback(webKit: webKit, video: self.player)
        let brand = MockUserAccountData.brandAccountWithSigninURL
        let primary = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, isSelected: false, signinURL: URL(string: "https://example.com/primary"))
        UserDefaults.standard.set(brand.id, forKey: "selectedBrandId")
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [brand, primary])
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        let client = MockYouTubeClient()
        let gate = AsyncGate()
        client.beforeWatchNextReturn = { _ in await gate.wait() }
        client.watchNextData.related = [MockYouTubeClient.makeVideo(videoId: "video-b")]
        self.player.youtubeClient = client
        self.player.play(video: self.video, usesCookieFreeDataStore: true)
        self.player.popOutToWindow()
        let skip = Task { await self.player.skipForward() }
        try #require(await eventually { client.getWatchNextCallCount == 1 })
        webKit.switchGate = {
            await gate.open()
            await skip.value
        }
        if manual {
            try await accounts.switchAccount(to: primary)
        } else {
            harness.client.accountsListResponse = AccountsListResponse(googleEmail: "second@example.test", accounts: [brand, primary])
            await accounts.fetchAccounts()
            await accounts.waitForSessionPin()
        }
        await gate.open()
        await skip.value
        #expect(self.player.currentVideo == self.video)
        #expect(self.controller.cookieFreeStores == [true, false])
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
