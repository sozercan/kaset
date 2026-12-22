import AVFoundation
import Foundation
import Testing
@testable import Kaset

@Suite("Playback session persistence", .serialized, .tags(.service))
@MainActor
struct PlaybackSessionStoreTests {
    private let harness = PlayerHarness()

    private func restored() -> PlayerService {
        let player = PlayerService()
        player.webPlayer = FakeMusicWebPlayer()
        player.queuePersistenceDefaults = self.harness.defaults
        player.smartShuffleConfig = self.harness.player.smartShuffleConfig
        return player
    }

    enum VerificationLoss: CaseIterable {
        case expireDuringLoad, expireDuringPrefetch, enterGuestDuringPrefetch
    }

    @Test("Session expiry keeps guest audio while Guest Mode clears the personal queue and prefetch", arguments: VerificationLoss.allCases)
    func revokePendingAudio(_ loss: VerificationLoss) async throws {
        let player = self.harness.player
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { self.harness.tearDown(removing: url) }
        let (auth, accounts) = try await self.harness.verifiedPlayback()
        let pending = loss == .expireDuringLoad ? "a" : "b"
        player.volume = 0
        player.transport.nativeQuality = { .auto }
        let gate = AsyncGate()
        var started = false
        var cancelled = false
        player.transport.resolveAudio = { id, _ in
            if id == pending, auth.hasPersonalAccount {
                started = true
                await gate.wait()
                cancelled = Task.isCancelled
                try Task.checkCancellation()
            }
            return TestFixtures.audioStream(url)
        }
        await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        try #require(await eventually(timeout: .seconds(5)) { started })
        let audio = try #require(player.nativeAudio)
        if loss == .enterGuestDuringPrefetch {
            await auth.enterGuestMode()
            await gate.open()
            #expect(await eventually { cancelled })
            #expect(player.queue.isEmpty)
            #expect(player.nativeAudio == nil)
            return
        }
        auth.sessionExpired()
        #expect(accounts.verifiedAccountId == nil)
        await gate.open()
        #expect(await eventually { cancelled && player.isPlaying && player.nativeAudio?.prepared != nil })
        if pending == "b" {
            #expect(player.nativeAudio === audio)
        }
    }

    @Test("Session expiry replaces only the account-backed successor of a playing guest track", arguments: [NativeTrackTransition.Style.gapless, .smooth])
    func replaceAccountSuccessor(style: NativeTrackTransition.Style) async throws {
        try await self.withAccountSuccessor(style) { auth, player, audio in
            let current = try #require(audio.engine.currentItem)
            let next = try #require(audio.prepared)
            auth.sessionExpired()
            #expect(audio.prepared == nil)
            #expect(next.incoming?.items().isEmpty != false)
            #expect(!audio.engine.items().contains(next.item))
            try #require(audio.engine.currentItem === current)
            #expect(player.isPlaying)
            #expect(await eventually { audio.prepared?.stream.requiresAccount == false })
            #expect(audio.engine.currentItem === current)
            #expect(self.harness.web.loads.isEmpty)
        }
    }

    @Test("Expiry after a gapless advance recovers the successor before the end notification", arguments: [false, true])
    func expireDuringHandoff(paused: Bool) async throws {
        try await self.withAccountSuccessor(.gapless) { auth, player, audio in
            let first = try #require(audio.engine.currentItem)
            if paused {
                player.transport.pause()
            }
            audio.engine.advanceToNextItem()
            try #require(audio.engine.currentItem === audio.prepared?.item)
            try #require(await audio.engine.seek(to: CMTime(seconds: 3, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero))
            let position = audio.engine.currentTime().seconds
            try #require(position >= 2.9 && player.currentIndex == 0)
            auth.sessionExpired()
            #expect(audio.engine.items().isEmpty)
            #expect(player.playingEntryID == player.queueEntries[1].id)
            #expect(player.currentTrack?.videoId == "b")
            #expect(abs(player.progress - position) < 0.5)
            let restored = self.restored()
            try #require(restored.session.restore())
            #expect(restored.currentIndex == 1)
            #expect(restored.progress == player.progress)
            NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: first)
            if paused {
                #expect(player.state == .paused)
                #expect(player.binding == .deferred(resumeAt: position))
                player.transport.resume()
            }
            #expect(await eventually { player.isPlaying && player.nativeAudio?.stream?.requiresAccount == false })
            #expect(player.binding.load?.videoId == "b")
            #expect(player.currentIndex == 1)
            #expect(player.progress >= 2.9)
        }
    }

    @Test("A gapless advance cannot transfer a personal queue into Guest Mode")
    func guestModeDuringHandoff() async throws {
        try await self.withAccountSuccessor(.gapless) { auth, player, audio in
            player.session.clearGuestPlaybackForAuthenticatedStartup()
            audio.engine.advanceToNextItem()
            try #require(audio.engine.currentItem === audio.prepared?.item)
            await auth.enterGuestMode()
            #expect(audio.engine.items().isEmpty)
            #expect(player.queue.isEmpty)
            let restored = self.restored()
            #expect(!restored.session.restore())
        }
    }

    private func withAccountSuccessor(
        _ style: NativeTrackTransition.Style,
        perform: @MainActor (AuthService, PlayerService, NativeMusicPlayback) async throws -> Void
    ) async throws {
        let player = self.harness.player
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { self.harness.tearDown(removing: url) }
        let (auth, accounts) = try await self.harness.verifiedPlayback()
        player.volume = 0
        player.transport.nativeQuality = { .auto }
        player.transport.nativeTransition = { NativeTrackTransition(style: style, seconds: 2) }
        player.transport.resolveAudio = { id, _ in
            NativeAudioStream(url: url, bitrate: 128_000, requiresAccount: id == "b" && accounts.verifiedAccountId != nil)
        }
        await player.playQueue(PlayerHarness.songs("a", "b", "c"), startingAt: 0)
        let audio = try #require(player.nativeAudio)
        try #require(await eventually { player.isPlaying && audio.prepared?.stream.requiresAccount == true })
        try await perform(auth, player, audio)
    }
}

extension PlaybackSessionStoreTests {
    @Test("A saved session restores queue, shuffle order, position, and stays deferred")
    func roundTrip() async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a", "b", "c", "d"), startingAt: 2)
        self.harness.confirm(progress: 33)
        player.toggleShuffle()
        let shuffled = player.queue.map(\.videoId)
        player.session.save()

        let restored = self.restored()
        #expect(restored.session.restore())
        #expect(restored.queue.map(\.videoId) == shuffled)
        #expect(restored.currentTrack?.videoId == "c")
        #expect(restored.shuffleMode == .on)
        #expect(restored.binding == .deferred(resumeAt: 33))
        #expect(restored.state == .paused)

        restored.toggleShuffle()
        #expect(restored.queue.map(\.videoId) == ["a", "b", "c", "d"])
    }

    @Test("Suggestions are not persisted, except the one that is playing")
    func suggestionsAreTransient() {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        let suggestion = QueueEntry(song: TestFixtures.makeSong(id: "s"), source: .suggested)
        player.playbackQueue = PlaybackQueue(entries: [QueueEntry(song: TestFixtures.makeSong(id: "a")), suggestion], currentIndex: 0)
        player.currentTrack = player.queueEntries[0].song
        player.playingEntryID = player.queueEntries[0].id
        player.session.save()

        let restored = self.restored()
        restored.session.restore()
        #expect(restored.queue.map(\.videoId) == ["a"])
    }

    @Test("Guest sessions drop account metadata")
    func guestSessionsStripAccountMetadata() {
        defer { self.harness.tearDown() }
        var song = TestFixtures.makeSong(id: "a")
        song.libraryMembership = .saved
        song.feedbackTokens = FeedbackTokens(add: "mock-add", remove: "mock-remove")
        let player = self.harness.player
        player.playbackQueue = PlaybackQueue(songs: [song])
        player.currentTrack = song
        player.playingEntryID = player.queueEntries[0].id
        player.session.save(ownerScope: PersistedPlaybackSession.guestScope)

        let restored = self.restored()
        restored.session.restore()
        #expect(restored.session.restoredOwnerScope == PersistedPlaybackSession.guestScope)
        #expect(restored.queue.first?.feedbackTokens == nil)
        #expect(restored.queue.first?.libraryMembership == .unknown)
    }

    @Test("A legacy queue restores and a corrupt session falls back to it")
    func legacyRestore() throws {
        defer { self.harness.tearDown() }
        let songs = PlayerHarness.songs("a", "b")
        try self.harness.defaults.set(JSONEncoder().encode(songs), forKey: "kaset.saved.queue")
        self.harness.defaults.set(1, forKey: "kaset.saved.queueIndex")
        self.harness.defaults.set(Data("not json".utf8), forKey: "kaset.saved.playbackSession")

        let restored = self.restored()
        #expect(restored.session.restore())
        #expect(restored.queue.map(\.videoId) == ["a", "b"])
        #expect(restored.currentTrack?.videoId == "b")
        #expect(restored.binding == .deferred(resumeAt: 0))
    }

    @Test("Sign-out during reauthentication clears both players and the saved queue without a window")
    func signOutClears() async throws {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-sapisid"
        let auth = AuthService(webKitManager: webKit)
        await auth.checkLoginStatus()
        let accounts = AccountService(ytMusicClient: self.harness.client, authService: auth, webKitManager: webKit)
        let video = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: player, youtubePlayer: video)
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        self.harness.confirm(progress: 24)
        let initial = self.harness.load
        video.play(video: MockYouTubeClient.makeVideo())
        video.watchRequest = .init(video: MockYouTubeClient.makeVideo(videoId: "pending"), startAt: nil)
        auth.sessionExpired()
        try #require(player.session.usesCookieFreeDataStore && self.harness.load?.token != initial?.token)
        try self.harness.confirm(progress: #require(self.harness.load?.startAt))
        #expect(player.progress == 24)
        webKit.invalidateResult = false
        #expect(await auth.signOut() == false)
        #expect(player.isPlaying)
        #expect(video.currentVideo != nil)
        #expect(video.watchRequest?.video.videoId == "pending")
        let saved = self.restored()
        try #require(saved.session.restore())
        #expect(saved.currentTrack?.videoId == "a")
        webKit.invalidateResult = true
        webKit.clearAllDataResult = false
        #expect(await auth.signOut() == false)
        #expect(auth.loginCleanupRequired)
        #expect(video.currentVideo == nil)
        #expect(video.watchRequest == nil)
        #expect(player.queue.isEmpty)
        #expect(player.currentTrack == nil)
        #expect(self.harness.web.calls.contains(.tearDown))
        let restored = self.restored()
        #expect(!restored.session.restore())
        #expect(restored.queue.isEmpty)
    }

    @Test("Cancelling a guest login keeps playback even if rollback requires clearing sign-in data")
    func cancelGuestLogin() async throws {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        let webKit = MockWebKitManager()
        webKit.cancelLoginResult = false
        let auth = AuthService(webKitManager: webKit)
        await auth.checkLoginStatus()
        let accounts = AccountService(ytMusicClient: self.harness.client, authService: auth, webKitManager: webKit)
        let video = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: player, youtubePlayer: video)
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        self.harness.confirm()
        auth.startLogin()
        try #require(await auth.prepareLogin())
        auth.cancelLoginIfNeeded()
        #expect(await auth.prepareLogin() == false)
        #expect(webKit.calls.contains("clearAllData"))
        #expect(player.isPlaying)
        #expect(player.currentTrack?.videoId == "a")
    }

    @Test("Login and failed cleanup change playback stores without a window", arguments: [false, true])
    func playbackDataStore(cleanupFails: Bool) async throws {
        defer { self.harness.tearDown() }
        let webKit = MockWebKitManager()
        let auth = AuthService(webKitManager: webKit)
        await auth.checkLoginStatus()
        if cleanupFails {
            auth.sessionExpired()
        }
        let accounts = AccountService(ytMusicClient: self.harness.client, authService: auth, webKitManager: webKit)
        let controller = MockYouTubeWatchPlaybackController()
        let video = YouTubePlayerService(playbackController: controller)
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: self.harness.player, youtubePlayer: video)
        await self.harness.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        self.harness.confirm()
        video.play(video: MockYouTubeClient.makeVideo(videoId: "v"), usesCookieFreeDataStore: auth.shouldUseCookieFreePlaybackDataStore)
        video.playback.update(playbackSample("v"))
        video.pause()
        auth.startLogin()
        try #require(await auth.prepareLogin())
        if cleanupFails {
            webKit.cancelLoginResult = false
            webKit.clearAllDataResult = false
            auth.cancelLoginIfNeeded()
            try #require(await eventually { auth.loginCleanupRequired })
        } else {
            self.harness.client.accountsListResponse = AccountsListResponse(googleEmail: nil, accounts: [MockUserAccountData.primaryAccount])
            await auth.completeLoginIfReady()
            try #require(await eventually { accounts.currentAccount != nil && !video.usesCookieFreeDataStore })
        }
        #expect(self.harness.web.calls.contains(.rebuild(cookieFree: cleanupFails)))
        #expect(video.playback.phase == .deferred)
        #expect(controller.cookieFreeStores == [!cleanupFails, cleanupFails])
        video.resume()
        #expect(controller.loads.last?.resumeAt == 10)
    }

    @Test("Startup clears a restored session owned by the other account boundary", arguments: [false, true])
    func startupOwnershipBoundary(guestOwned: Bool) async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        player.session.save(ownerScope: guestOwned ? PersistedPlaybackSession.guestScope : PersistedPlaybackSession.authenticatedScope)

        let kept = self.restored()
        #expect(kept.session.restore())
        if guestOwned {
            kept.session.clearPlaybackForGuestStartup()
        } else {
            kept.session.clearGuestPlaybackForAuthenticatedStartup()
        }
        #expect(kept.queue.map(\.videoId) == ["a", "b"])

        let cleared = self.restored()
        #expect(cleared.session.restore())
        if guestOwned {
            cleared.session.clearGuestPlaybackForAuthenticatedStartup()
        } else {
            cleared.session.clearPlaybackForGuestStartup()
        }
        #expect(cleared.queue.isEmpty)
        #expect(cleared.currentTrack == nil)
        let next = self.restored()
        #expect(!next.session.restore())
    }

    @Test("Results requested before a privacy boundary cannot install a queue after it")
    func privacyBoundaryDiscardsPendingResults() async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        let intent = player.beginMusicPlaybackIntent()

        player.session.clearPlaybackForSignOut()

        #expect(player.queueLoader.installQueue(PlayerHarness.songs("b"), startingAt: 0, deferringSmartShuffleFill: false, intent: intent) == nil)
        #expect(player.queue.isEmpty)
    }

    @Test("Replaying a queue entry does not write its stale like status into the shared cache")
    func replayKeepsLikeCache() async {
        defer { self.harness.tearDown() }
        let likes = SongLikeStatusManager()
        let player = self.harness.player
        player.setSongLikeStatusManager(likes)
        var song = TestFixtures.makeSong(id: "a")
        song.likeStatus = .like
        await player.playQueue([song] + PlayerHarness.songs("b"), startingAt: 0)
        likes.setStatus(.indifferent, for: "a")

        await player.playFromQueue(at: 0)

        #expect(likes.status(for: "a") == .indifferent)
        #expect(player.currentTrackLikeStatus == .indifferent)
    }

    @Test("Switching accounts reloads the playing track without account metadata")
    func identitySwitchReloads() async {
        defer { self.harness.tearDown() }
        var song = TestFixtures.makeSong(id: "a")
        song.feedbackTokens = FeedbackTokens(add: "mock-add", remove: "mock-remove")
        let player = self.harness.player
        await player.playQueue([song], startingAt: 0)
        self.harness.confirm(progress: 12)
        let token = self.harness.load?.token
        let intent = player.currentMusicPlaybackIntent

        player.session.reloadCurrentTrackForIdentitySwitch()

        #expect(!player.acceptsMusicPlaybackIntent(intent))
        #expect(player.currentTrack?.feedbackTokens == nil)
        #expect(self.harness.load?.token != token)
        #expect(self.harness.load?.startAt == 12)
    }
}
