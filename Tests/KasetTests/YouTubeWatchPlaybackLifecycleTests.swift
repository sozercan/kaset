import Foundation
import Testing
@testable import Kaset

@Suite("YouTube watch playback lifecycle", .serialized)
@MainActor
struct YouTubeWatchPlaybackLifecycleTests {
    private let controller = MockYouTubeWatchPlaybackController()
    private let client = MockYouTubeClient()
    private let player: YouTubePlayerService
    private let video = YouTubePlayingVideo(MockYouTubeClient.makeVideo(videoId: "video-a"))

    init() {
        self.player = YouTubePlayerService(
            playbackController: self.controller,
            shouldPopOutOnNavigateAway: { true }
        )
    }

    @Test("A timestamped link starts once and the watch page adopts the load")
    func timestampedLink() {
        YouTubeWatchPlaybackLifecycle.openLink(
            .init(videoId: self.video.videoId, startAt: 90), player: self.player, usesCookieFreeDataStore: true
        )
        self.present()
        #expect(self.controller.loads.map(\.resumeAt) == [90])
        self.player.playback.update(playbackSample(self.video.videoId, progress: 90))

        YouTubeWatchPlaybackLifecycle.openLink(
            .init(videoId: self.video.videoId, startAt: 12), player: self.player, usesCookieFreeDataStore: true
        )
        #expect(self.controller.loads.count == 1)
        #expect(self.player.playback.resumePoint == 12)
    }

    @Test("A link at or past the end leaves the current video paused", arguments: [100.0, 120.0])
    func linkAtEnd(startAt: Double) {
        self.player.play(video: self.video)
        self.player.playback.update(playbackSample(self.video.videoId, progress: 90))
        self.controller.clearLog()

        YouTubeWatchPlaybackLifecycle.openLink(
            .init(videoId: self.video.videoId, startAt: startAt), player: self.player, usesCookieFreeDataStore: false
        )

        #expect(self.player.watchConclusion != nil)
        #expect(self.controller.log == ["cancelSeek", "seek(99.5)", "pause"])
    }

    @Test("A link past the end keeps a deferred video paused")
    func linkAtEndWhileDeferred() {
        self.player.play(video: self.video)
        self.player.playback.update(playbackSample(self.video.videoId, progress: 90))
        self.player.pause()
        self.player.reloadCurrentVideoForIdentitySwitch()
        self.controller.clearLog()

        YouTubeWatchPlaybackLifecycle.openLink(
            .init(videoId: self.video.videoId, startAt: 120), player: self.player, usesCookieFreeDataStore: false
        )

        #expect(self.player.playback.phase == .deferred)
        #expect(!self.player.playback.intent.wantsPlayback)
        #expect(self.controller.log.isEmpty)
    }

    @Test("A link before the end resumes a video that has concluded")
    func linkBeforeEnd() {
        self.player.play(video: self.video)
        self.player.playback.update(playbackSample(self.video.videoId, progress: 90))
        self.player.seek(to: 100)
        self.controller.clearLog()

        YouTubeWatchPlaybackLifecycle.openLink(
            .init(videoId: self.video.videoId, startAt: 30), player: self.player, usesCookieFreeDataStore: false
        )

        #expect(self.controller.log == ["recoverySeek(30.0,video-a)", "play"])
    }

    @Test("A newer link supersedes a loading offset without losing the queue")
    func replacePendingOffset() {
        self.player.play(video: self.video, startAt: 30)
        let next = MockYouTubeClient.makeVideo(videoId: "video-b")
        self.player.setUpNext([next])

        YouTubeWatchPlaybackLifecycle.openLink(
            .init(videoId: self.video.videoId, startAt: 45), player: self.player, usesCookieFreeDataStore: false
        )

        #expect(self.controller.loads.last?.resumeAt == 45)
        #expect(self.player.upNext == [next])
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

    private func pendingSkip(cookieFree: Bool = false) async throws -> (AsyncGate, Task<Void, Never>) {
        let gate = AsyncGate()
        self.client.beforeWatchNextReturn = { _ in await gate.wait() }
        self.client.watchNextData.related = [MockYouTubeClient.makeVideo(videoId: "video-b")]
        self.player.youtubeClient = self.client
        self.player.play(video: self.video, usesCookieFreeDataStore: cookieFree)
        self.player.playback.update(playbackSample(self.video.videoId))
        self.player.popOutToWindow()
        let skip = Task { await self.player.skipForward() }
        try #require(await eventually { self.client.getWatchNextCallCount == 1 })
        return (gate, skip)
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
        let (gate, skip) = try await self.pendingSkip()
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(accounts.verifiedAccountId == (fallback ? primary.id : brand.id))
        #expect(self.controller.cookieFreeStores == [false, true, false])
        await gate.open()
        await skip.value
        #expect(self.player.currentVideo?.videoId == "video-b")
        #expect(self.client.requestedWatchNextVideoIds == [self.video.videoId])
        #expect(self.player.surfaceLocation == .floating)
    }

    enum BrowserFallback: CaseIterable {
        case missingBrand, unconfirmed, changedOwner, missingPrimary, failedPrimary
    }

    @Test("Automatic primary fallback preserves a pending skip only for the original owner", arguments: BrowserFallback.allCases)
    func browserFallback(reason: BrowserFallback) async throws {
        let harness = PlayerHarness()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let webKit = MockWebKitManager()
        let (_, accounts) = try await harness.verifiedPlayback(webKit: webKit, video: self.player)
        let brand = MockUserAccountData.brandAccountWithSigninURL
        let primary = MockUserAccountData.primaryAccount
        UserDefaults.standard.set(brand.id, forKey: "selectedBrandId")
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [brand, MockUserAccountData.minimalAccount])
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        let (gate, skip) = try await self.pendingSkip()
        let expired = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, isSelected: true, signinURL: URL(string: "https://example.com/primary"))
        let profiles = reason == .missingBrand ? [primary] : [reason == .failedPrimary ? expired : primary, brand]
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: profiles)
        webKit.switchErrors = [SessionSwitchError.timedOut, SessionSwitchError.timedOut]
        webKit.switchGate = { @MainActor in
            let email = reason == .changedOwner ? "second@example.test" : "first@example.test"
            let refreshed = reason == .unconfirmed ? MockUserAccountData.minimalAccount : primary
            let profiles = reason == .missingPrimary ? [MockUserAccountData.selectedBrandAccount, brand] : [refreshed]
            harness.client.accountsListResponse = AccountsListResponse(googleEmail: email, accounts: profiles)
        }
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(accounts.currentAccount == (reason == .missingPrimary ? brand : accounts.accounts.first(where: \.isPrimary)))
        #expect(self.player.usesCookieFreeDataStore == (reason == .unconfirmed || reason == .missingPrimary))
        #expect((accounts.currentFavoritesScopeID == nil) == (reason == .changedOwner))
        await gate.open()
        await skip.value
        #expect(self.player.currentVideo?.videoId == (reason == .changedOwner ? self.video.videoId : "video-b"))
        #expect(self.client.requestedWatchNextVideoIds == [self.video.videoId])
    }

    enum AccountChange: CaseIterable {
        case owner, profile, guest
    }

    @Test("An account change cancels the pending skip even when the video is already cookie-free", arguments: AccountChange.allCases)
    func cookieFreeAccountChange(change: AccountChange) async throws {
        let harness = PlayerHarness()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let webKit = MockWebKitManager()
        let (auth, accounts) = try await harness.verifiedPlayback(webKit: webKit, video: self.player)
        let brand = MockUserAccountData.brandAccountWithSigninURL
        let primary = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, isSelected: false, signinURL: URL(string: "https://example.com/primary"))
        UserDefaults.standard.set(brand.id, forKey: "selectedBrandId")
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [brand, primary])
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        if change == .guest {
            await auth.enterGuestMode()
        }
        let (gate, skip) = try await self.pendingSkip(cookieFree: true)
        webKit.switchGate = {
            await gate.open()
            await skip.value
        }
        if change != .owner {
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

    enum PrimaryVerification: CaseIterable {
        case browser, navigation, recovery
    }

    @Test("Retrying primary verification keeps the pending skip only for the same owner", arguments: [true, false], PrimaryVerification.allCases)
    func retryPrimary(sameOwner: Bool, verification: PrimaryVerification) async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-session"
        let auth = AuthService(webKitManager: webKit)
        let accounts = AccountService(ytMusicClient: harness.client, authService: auth, webKitManager: webKit)
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: harness.player, youtubePlayer: self.player)
        await auth.checkLoginStatus()
        let primary = MockUserAccountData.minimalAccount
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer { UserDefaults.standard.set(saved, forKey: "selectedBrandId") }
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [primary])
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        let scope = try #require(accounts.currentAccountScopeID)
        let (gate, skip) = try await self.pendingSkip()
        let url = verification == .browser ? nil : URL(string: "https://example.com/primary")
        let selected = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, isSelected: true, signinURL: url)
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: sameOwner ? "first@example.test" : "second@example.test", accounts: [selected])
        if verification == .recovery {
            webKit.switchErrors = [SessionSwitchError.timedOut]
            await #expect(throws: SessionSwitchError.self) { try await accounts.switchAccount(to: primary) }
        } else {
            try await accounts.switchAccount(to: primary)
        }
        await accounts.waitForSessionPin()
        await gate.open()
        await skip.value
        #expect(accounts.currentAccount == selected)
        #expect((accounts.currentAccountScopeID == scope) == sameOwner)
        #expect(self.player.currentVideo?.videoId == (sameOwner ? "video-b" : self.video.videoId))
        #expect(self.client.requestedWatchNextVideoIds == [self.video.videoId])
        #expect(!self.player.usesCookieFreeDataStore)
    }
}

extension YouTubeWatchPlaybackLifecycleTests {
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
        let card = MockYouTubeClient.makeVideo(videoId: "video-b")
        let next = YouTubePlayingVideo(card)
        self.present()
        self.player.playback.update(playbackSample(self.video.videoId))
        self.player.setUpNext([card])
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
