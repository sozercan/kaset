import AVFoundation
import Foundation
import Testing
@testable import Kaset

@Suite("Guest Mode playback", .serialized, .tags(.service))
@MainActor
struct GuestModePlaybackTests {
    private let harness = PlayerHarness()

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
        video.watchRequest = MockYouTubeClient.makeVideo(videoId: "pending")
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
        self.harness.client.accountsListResponse = AccountsListResponse(googleEmail: nil, accounts: [brand])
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
        await auth.exitGuestMode(activeAccountID: accounts.currentAccount?.id)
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
        try #require(await eventually { auth.loginCleanupRequired })
        let restored = PlayerService()
        restored.webPlayer = FakeMusicWebPlayer()
        restored.queuePersistenceDefaults = self.harness.defaults
        try #require(restored.session.restore())
        #expect(restored.session.restoredOwnerScope == PersistedPlaybackSession.authenticatedScope)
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
