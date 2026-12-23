import AVFoundation
import Foundation
import Testing
@testable import Kaset

@Suite("Guest Mode playback", .serialized, .tags(.service))
@MainActor
struct GuestModePlaybackTests {
    private let harness = PlayerHarness()

    @Test("Video stays cookie-free on Guest Mode exit until the browser profile is confirmed", arguments: [false, true], [false, true])
    func guestVideoRecovery(reselect: Bool, paused: Bool) async throws {
        defer { self.harness.tearDown() }
        let controller = MockYouTubeWatchPlaybackController()
        let video = YouTubePlayerService(playbackController: controller)
        let (auth, accounts) = try await self.harness.verifiedPlayback(video: video)
        let primary = MockUserAccountData.primaryAccount
        await self.confirmProfile(primary, with: accounts)
        try #require(accounts.currentAccount == primary && accounts.verifiedAccountId == nil)
        await auth.enterGuestMode()
        video.play(video: MockYouTubeClient.makeVideo(videoId: "v"))
        video.playback.update(playbackSample("v", progress: 32))
        if paused {
            video.pause()
        }
        self.harness.client.shouldThrowError = URLError(.timedOut)
        if reselect {
            try await accounts.switchAccount(to: primary)
        } else {
            await auth.exitGuestMode()
        }
        try #require(await eventually { !accounts.isLoading && accounts.lastErrorWasFetch })
        #expect(controller.cookieFreeStores == [true])
        self.harness.client.shouldThrowError = nil
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(controller.cookieFreeStores == [true, false])
        #expect(controller.loads.count == (paused ? 1 : 2))
        if paused {
            video.resume()
        }
        #expect(controller.loads.last?.resumeAt == 32)
    }

    enum LoginStart: CaseIterable {
        case signedOut, failedRestore, cancelledLogin
    }

    private func prepareLoginStart(_ start: LoginStart, auth: AuthService, webKit: MockWebKitManager) async throws {
        webKit.waitForInitialCookieRestoreResult = start == .failedRestore ? .failed : .ready
        await auth.checkLoginStatus()
        guard start != .signedOut else { return }
        if start == .cancelledLogin {
            auth.startLogin()
            try #require(await auth.prepareLogin())
            webKit.cancelLoginResult = false
            webKit.clearAllDataResult = false
            auth.cancelLoginIfNeeded()
        }
        try #require(await eventually { auth.phase == .cleanupRequired(start == .cancelledLogin ? .noSession : .sessionLost) })
        webKit.clearAllDataResult = true
        webKit.waitForInitialCookieRestoreResult = .ready
    }

    private func confirmProfile(_ account: UserAccount, with accounts: AccountService) async {
        self.harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [account], selectedAccountID: account.signinURL == nil ? account.id : nil)
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(accounts.verifiedAccountId == (account.signinURL == nil ? nil : account.id))
    }

    private func bindPlayback(webKit: MockWebKitManager, video: YouTubePlayerService) -> (AuthService, AccountService) {
        let auth = AuthService(webKitManager: webKit)
        let accounts = AccountService(ytMusicClient: self.harness.client, authService: auth, webKitManager: webKit)
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: self.harness.player, youtubePlayer: video)
        return (auth, accounts)
    }

    @Test("Music and new videos stay cookie-free after login until profile confirmation", arguments: LoginStart.allCases)
    func startupCleanupRecovery(start: LoginStart) async throws {
        defer { self.harness.tearDown() }
        let webKit = MockWebKitManager()
        let controller = MockYouTubeWatchPlaybackController()
        let video = YouTubePlayerService(playbackController: controller)
        let (auth, accounts) = self.bindPlayback(webKit: webKit, video: video)
        try await self.prepareLoginStart(start, auth: auth, webKit: webKit)
        await self.harness.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        self.harness.confirm(progress: 15)
        self.harness.web.reset()
        await auth.retryRecovery()
        #expect(self.harness.player.usesCookieFreeDataStore)
        self.harness.client.shouldThrowError = URLError(.timedOut)
        auth.startLogin()
        try #require(await auth.prepareLogin())
        await auth.completeLoginIfReady()
        try #require(await eventually { !accounts.isLoading && accounts.lastErrorWasFetch })
        #expect(self.harness.player.usesCookieFreeDataStore)
        #expect(!self.harness.web.calls.contains(.rebuild(cookieFree: false)))
        video.play(video: MockYouTubeClient.makeVideo())
        #expect(controller.cookieFreeStores == [true])
        self.harness.client.shouldThrowError = nil
        await self.confirmProfile(MockUserAccountData.primaryAccount, with: accounts)
        #expect(!self.harness.player.usesCookieFreeDataStore)
        #expect(controller.cookieFreeStores == [true, false])
        #expect(self.harness.load?.startAt == 15)
    }

    @Test("Signing in saves a paused guest queue for authenticated startup without resuming it", arguments: [false, true])
    func pausedGuestQueueAfterLogin(saveOnQuit: Bool) async throws {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        let video = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        let (auth, accounts) = self.bindPlayback(webKit: MockWebKitManager(), video: video)
        await auth.checkLoginStatus()
        player.session.clearPlaybackForGuestStartup()
        await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        self.harness.confirm(progress: 15)
        await player.pause()
        player.session.save()
        try #require(player.session.owner == .guest)
        self.harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [MockUserAccountData.primaryAccount], selectedAccountID: "primary")
        auth.startLogin()
        try #require(await auth.prepareLogin())
        await auth.completeLoginIfReady()
        try #require(await eventually { accounts.currentAccount != nil && !player.usesCookieFreeDataStore })
        #expect(player.binding == .deferred(resumeAt: 15))
        if saveOnQuit {
            player.session.save()
        }
        let restored = PlayerService()
        restored.webPlayer = FakeMusicWebPlayer()
        restored.queuePersistenceDefaults = self.harness.defaults
        try #require(restored.session.restore())
        restored.session.clearGuestPlaybackForAuthenticatedStartup()
        #expect(restored.queue.map(\.videoId) == ["a", "b"])
        #expect(restored.binding == .deferred(resumeAt: 15))
    }

    enum PendingSkip: CaseIterable {
        case related, empty, paused, ended

        var advances: Bool {
            self == .related || self == .ended
        }
    }

    @Test("Profile confirmation keeps the original Watch Next request", arguments: PendingSkip.allCases, PlayerHarness.ProfileConfirmation.allCases)
    func skipDuringProfileConfirmation(result: PendingSkip, profile: PlayerHarness.ProfileConfirmation) async throws {
        defer { self.harness.tearDown() }
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-session"
        let controller = MockYouTubeWatchPlaybackController()
        let video = YouTubePlayerService(playbackController: controller)
        let (auth, accounts) = self.bindPlayback(webKit: webKit, video: video)
        await auth.checkLoginStatus()
        let client = MockYouTubeClient()
        video.youtubeClient = client
        let gate = AsyncGate()
        client.beforeWatchNextReturn = { _ in await gate.wait() }
        client.watchNextData.related = result == .empty ? [] : [MockYouTubeClient.makeVideo(videoId: "b")]
        video.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        video.playback.update(playbackSample("a"))
        if profile != .browser {
            video.popOutToWindow()
        }
        var finishedOn: String?
        let skip = Task {
            await video.skipForward()
            finishedOn = video.currentVideo?.videoId
        }
        try #require(await eventually { client.getWatchNextCallCount == 1 })
        if result == .paused {
            video.pause()
        } else if result == .ended {
            #expect(video.playback.end(videoId: "a", eventIssuedAt: YouTubeIntentClock.nowMilliseconds + 100))
        }
        await self.harness.confirmProfile(profile, accounts: accounts, webKit: webKit)
        if result == .paused {
            #expect(await eventually { finishedOn != nil })
        }
        await gate.open()
        await skip.value

        #expect(finishedOn == (result.advances ? "b" : "a"))
        #expect(client.requestedWatchNextVideoIds == ["a"])
        #expect(client.getWatchNextCompletionCount == (result == .paused ? 0 : 1))
        #expect(controller.cookieFreeStores == (result.advances ? [true, false, false] : [true, false]))
        #expect(video.surfaceLocation == (profile == .browser ? .inline : .floating))
        #expect(video.skipNavigationRequest?.videoId == (result.advances && profile == .browser ? "b" : nil))
    }

    @Test("Video queue navigation stays cookie-free while the browser profile is unconfirmed")
    func videoQueueRecovery() async throws {
        defer { self.harness.tearDown() }
        let controller = MockYouTubeWatchPlaybackController()
        let video = YouTubePlayerService(playbackController: controller)
        let (auth, accounts) = try await self.harness.verifiedPlayback(video: video)
        video.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        video.setUpNext([MockYouTubeClient.makeVideo(videoId: "b")])
        auth.sessionExpired()
        try #require(accounts.verifiedAccountId == nil && self.harness.player.usesCookieFreeDataStore)
        await video.skipForward()
        #expect(video.currentVideo?.videoId == "b" && controller.cookieFreeStores.last == true)
        video.skipBackward()
        #expect(video.currentVideo?.videoId == "a" && controller.cookieFreeStores.last == true)
    }
}

extension GuestModePlaybackTests {
    @Test("A floating video switches stores on expiry before it can resume during a failed profile lookup", arguments: [false, true])
    func floatingVideoRecovery(paused: Bool) async throws {
        defer { self.harness.tearDown() }
        let controller = MockYouTubeWatchPlaybackController()
        let video = YouTubePlayerService(playbackController: controller)
        let (auth, accounts) = try await self.harness.verifiedPlayback(video: video)
        video.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        video.playback.update(playbackSample("a", progress: 32))
        video.popOutToWindow()
        if paused {
            video.pause()
        }
        auth.sessionExpired()
        #expect(controller.cookieFreeStores == [false, true])
        #expect(controller.loads.count == (paused ? 1 : 2))
        self.harness.client.shouldThrowError = URLError(.timedOut)
        auth.startLogin()
        try #require(await auth.prepareLogin())
        await auth.completeLoginIfReady()
        try #require(await eventually { !accounts.isLoading && accounts.lastErrorWasFetch })
        if paused {
            video.resume()
        }
        #expect(controller.cookieFreeStores.last == true)
        #expect(controller.loads.last?.resumeAt == 32)
        #expect(video.surfaceLocation == .floating)
    }

    @Test("Unconfirmed Guest Mode exits keep WebKit isolated until the primary is selected", arguments: [false, true], [false, true])
    func unconfirmedGuestExit(reselect: Bool, lookupFails: Bool) async throws {
        let player = self.harness.player
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            self.harness.tearDown()
        }
        let (auth, accounts) = try await self.harness.verifiedPlayback()
        let primary = MockUserAccountData.primaryAccount
        UserDefaults.standard.set(primary.id, forKey: "selectedBrandId")
        let confirmed = AccountsListResponse(googleEmail: "first@example.test", accounts: [primary], selectedAccountID: primary.id)
        self.harness.client.accountsListResponse = confirmed
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        try #require(accounts.currentAccount == primary && accounts.verifiedAccountId == nil)
        await auth.enterGuestMode()
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        self.harness.confirm(progress: 15)
        self.harness.web.reset()
        self.harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [MockUserAccountData.minimalAccount, MockUserAccountData.selectedBrandAccount], selectedAccountID: MockUserAccountData.selectedBrandAccount.id)
        if lookupFails {
            self.harness.client.shouldThrowError = URLError(.timedOut)
        }
        if reselect {
            try await accounts.switchAccount(to: primary)
        } else {
            await auth.exitGuestMode()
        }
        try #require(await eventually { !accounts.isLoading && (accounts.lastErrorWasFetch || accounts.currentAccount == MockUserAccountData.minimalAccount) })
        await accounts.waitForSessionPin()
        #expect(auth.hasPersonalAccount && player.usesCookieFreeDataStore)
        #expect(!self.harness.web.calls.contains(.rebuild(cookieFree: false)))
        self.harness.client.shouldThrowError = nil
        self.harness.client.accountsListResponse = confirmed
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        #expect(!player.usesCookieFreeDataStore && accounts.verifiedAccountId == nil)
        #expect(self.harness.load?.startAt == 15)
    }

    @Test("Guest Mode stops a floating video and drops pending video requests without a window", arguments: [false, true])
    func enterGuestMode(paused: Bool) async throws {
        defer { self.harness.tearDown() }
        let video = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        let (auth, _) = try await self.harness.verifiedPlayback(video: video)
        video.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        video.playback.update(playbackSample("a"))
        video.popOutToWindow()
        if paused {
            video.pause()
        }
        video.watchRequest = .init(video: MockYouTubeClient.makeVideo(videoId: "pending"), startAt: nil)
        await auth.enterGuestMode()
        #expect(video.currentVideo == nil)
        #expect(video.surfaceLocation == .none)
        #expect(video.watchRequest == nil)
    }

    @Test("Leaving Guest Mode restores verified playback without a window", arguments: [false, true])
    func exitGuestMode(paused: Bool) async throws {
        let player = self.harness.player
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { self.harness.tearDown(removing: url) }
        let (auth, accounts) = try await self.harness.verifiedPlayback()
        await auth.enterGuestMode()
        player.volume = 0
        player.transport.nativeQuality = { .auto }
        player.transport.resolveAudio = { _, _ in NativeAudioStream(url: url, bitrate: 128_000, requiresAccount: auth.hasPersonalAccount) }
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        try #require(await eventually { player.isPlaying && player.nativeAudio?.stream?.requiresAccount == false })
        if paused {
            player.transport.pause()
        }
        try await accounts.switchAccount(to: MockUserAccountData.brandAccountWithSigninURL)
        if paused {
            #expect(player.state == .paused)
            player.transport.resume()
        }
        #expect(await eventually { player.isPlaying && player.nativeAudio?.stream?.requiresAccount == true })
    }

    @Test("Leaving Guest Mode verifies an unresolved profile and upgrades playing audio without a window")
    func resolveOnGuestExit() async throws {
        let player = self.harness.player
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { self.harness.tearDown(removing: url) }
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-sapisid"
        let auth = AuthService(webKitManager: webKit)
        await auth.checkLoginStatus()
        let accounts = AccountService(ytMusicClient: self.harness.client, authService: auth, webKitManager: webKit)
        let video = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: player, youtubePlayer: video)
        let brand = MockUserAccountData.brandAccountWithSigninURL
        self.harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [brand], selectedAccountID: nil)
        webKit.switchErrors = [SessionSwitchError.timedOut]
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        try #require(accounts.currentAccount == brand && accounts.verifiedAccountId == nil)
        await auth.enterGuestMode()
        player.volume = 0
        player.transport.nativeQuality = { .auto }
        player.transport.resolveAudio = { _, _ in
            NativeAudioStream(url: url, bitrate: 128_000, requiresAccount: accounts.verifiedAccountId == brand.id)
        }
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        try #require(await eventually { player.isPlaying && player.nativeAudio?.stream?.requiresAccount == false })
        await auth.exitGuestMode()
        #expect(await eventually { player.isPlaying && player.nativeAudio?.stream?.requiresAccount == true })
        #expect(accounts.verifiedAccountId == brand.id)
    }

    @Test("Failed cleanup keeps the saved queue personal during reauthentication", arguments: [false, true])
    func personalQueueAfterCleanup(paused: Bool) async throws {
        let player = self.harness.player
        defer { self.harness.tearDown() }
        let webKit = MockWebKitManager()
        let (auth, _) = try await self.harness.verifiedPlayback(webKit: webKit)
        await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        self.harness.confirm()
        if paused {
            player.transport.pause()
        }
        auth.sessionExpired()
        auth.startLogin()
        try #require(await auth.prepareLogin())
        webKit.cancelLoginResult = false
        webKit.clearAllDataResult = false
        auth.cancelLoginIfNeeded()
        try #require(await eventually { auth.phase == .cleanupRequired(.sessionLost) })
        let restored = PlayerService()
        restored.webPlayer = FakeMusicWebPlayer()
        restored.queuePersistenceDefaults = self.harness.defaults
        try #require(restored.session.restore())
        #expect(restored.session.owner != nil && restored.session.owner != .guest)
        restored.session.clearPlaybackForGuestStartup()
        #expect(restored.queue.isEmpty)
    }

    @Test("Sign-out stops Low quality audio in Guest Mode")
    func signOutGuestAudio() async throws {
        let player = self.harness.player
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { self.harness.tearDown(removing: url) }
        let (auth, accounts) = try await self.harness.verifiedPlayback()
        await auth.enterGuestMode()
        try #require(auth.isGuestModeEnabled)
        player.volume = 0
        player.transport.nativeQuality = { .low }
        player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        try #require(await eventually { player.isPlaying })
        let audio = try #require(player.nativeAudio)
        try #require(await auth.signOut())
        #expect(accounts.verifiedAccountId == nil)
        #expect(audio.engine.items().isEmpty)
        #expect(player.nativeAudio == nil)
        #expect(player.queue.isEmpty)
    }
}
