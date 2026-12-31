import Foundation
import Testing
@testable import Kaset

@Suite("Remote music commands", .serialized, .tags(.service))
@MainActor
struct RemoteMusicCommandIngressTests {
    private static let songs = ["current", "next", "last"].map { TestFixtures.makeSong(id: $0, duration: 180) }

    private static func now() -> Double {
        Date().timeIntervalSince1970 * 1000
    }

    enum NewerCommand: CaseIterable {
        case none, remotePlay, localPlay, resume, pause

        @MainActor
        func apply(to player: PlayerService, after capturedAt: Double) async {
            switch self {
            case .none: break
            case .remotePlay:
                await NowPlayingManager.handleMusic(.play, issuedAt: capturedAt.nextUp, player: player, usesSkipStyle: false)
            case .localPlay:
                player.transport.pause()
                await player.playPause()
            case .resume:
                player.transport.pause()
                await player.resume()
            case .pause:
                await player.pause()
            }
        }
    }

    @Test("Browser confirmation and account verification preserve queued music commands", arguments: NewerCommand.allCases, PlayerHarness.ProfileConfirmation.allCases)
    func pauseDuringProfileConfirmation(newer: NewerCommand, profile: PlayerHarness.ProfileConfirmation) async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let player = harness.player
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-session"
        let auth = AuthService(webKitManager: webKit)
        let accounts = AccountService(ytMusicClient: harness.client, authService: auth, webKitManager: webKit)
        let video = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: player, youtubePlayer: video)
        await auth.checkLoginStatus()
        await player.playQueue(Self.songs, startingAt: 0)
        harness.confirm(progress: 27)
        try #require(player.session.usesCookieFreeDataStore)
        let capturedAt = player.musicPlaybackIntentIssuedAt.nextUp
        await newer.apply(to: player, after: capturedAt)
        try #require(player.binding.wantsPlayback == (newer != .pause))
        let previous = player.currentMusicPlaybackIntent
        let reservation = player.reserveMusicPlaybackIntent()
        await harness.confirmProfile(profile, accounts: accounts, webKit: webKit)
        try #require(!player.session.usesCookieFreeDataStore)
        #expect(!player.acceptsMusicPlaybackIntent(previous))
        #expect(!player.acceptsMusicPlaybackReservation(reservation))

        await NowPlayingManager.handleMusic(newer == .pause ? .play : .pause, issuedAt: capturedAt, player: player, usesSkipStyle: false)

        #expect(player.binding.wantsPlayback == (newer != .none && newer != .pause))
        #expect(player.progress == 27)
    }

    @Test("A manual account switch rejects a Pause captured during navigation")
    func pauseDuringAccountSwitch() async throws {
        let harness = PlayerHarness()
        let webKit = MockWebKitManager()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let (_, accounts) = try await harness.verifiedPlayback(webKit: webKit)
        let brand = MockUserAccountData.brandAccountWithSigninURL
        let primary = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, isSelected: false, signinURL: URL(string: "https://example.com/primary"))
        UserDefaults.standard.set(brand.id, forKey: "selectedBrandId")
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: nil, accounts: [brand, primary])
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        await harness.player.playQueue(Self.songs, startingAt: 0)
        harness.confirm(progress: 27)
        var capturedAt: Double?
        webKit.switchGate = { @MainActor in capturedAt = Self.now() }
        try await accounts.switchAccount(to: primary)
        try #require(accounts.verifiedAccountId == primary.id)
        let issuedAt = try #require(capturedAt)
        await NowPlayingManager.handleMusic(.pause, issuedAt: issuedAt, player: harness.player, usesSkipStyle: false)
        #expect(harness.player.binding.wantsPlayback)
        #expect(harness.player.progress == 27)
        await NowPlayingManager.handleMusic(.pause, issuedAt: Self.now(), player: harness.player, usesSkipStyle: false)
        #expect(!harness.player.binding.wantsPlayback)
    }

    @Test("A primary owner change expires Pause at browser confirmation or navigation commit", arguments: [false, true])
    func pauseDuringOwnerChange(navigates: Bool) async throws {
        let harness = PlayerHarness()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-session"
        let auth = AuthService(webKitManager: webKit)
        let accounts = AccountService(ytMusicClient: harness.client, authService: auth, webKitManager: webKit)
        let video = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: harness.player, youtubePlayer: video)
        await auth.checkLoginStatus()
        let primary = MockUserAccountData.minimalAccount
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [primary])
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        await harness.player.playQueue(Self.songs, startingAt: 0)
        harness.confirm(progress: 27)
        let url = navigates ? URL(string: "https://example.com/primary") : nil
        let selected = UserAccount.from(name: "Primary", handle: nil, brandId: nil, thumbnailURL: nil, isSelected: true, signinURL: url)
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "second@example.test", accounts: [selected])
        var capturedAt = Self.now()
        webKit.switchGate = { @MainActor in
            await NowPlayingManager.handleMusic(.pause, issuedAt: capturedAt, player: harness.player, usesSkipStyle: false)
            #expect(harness.player.binding.wantsPlayback)
            capturedAt = Self.now()
        }
        try await accounts.switchAccount(to: primary)
        try #require(!harness.player.session.usesCookieFreeDataStore)
        await NowPlayingManager.handleMusic(.pause, issuedAt: capturedAt, player: harness.player, usesSkipStyle: false)
        #expect(harness.player.binding.wantsPlayback)
        #expect(harness.player.progress == 27)
    }

    @Test("A pending Mix Next survives profile confirmation but cannot advance under another owner", arguments: [true, false], [true, false])
    func nextDuringConfirmation(sameOwner: Bool, queued: Bool) async throws {
        let harness = PlayerHarness()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-session"
        let auth = AuthService(webKitManager: webKit)
        let accounts = AccountService(ytMusicClient: harness.client, authService: auth, webKitManager: webKit)
        let video = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController())
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: harness.player, youtubePlayer: video)
        await auth.checkLoginStatus()
        let primary = MockUserAccountData.minimalAccount
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [primary])
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        let gate = await harness.playMixWithDelayedContinuation()
        harness.confirm(progress: 27)
        let issued = Self.now()
        let next = queued ? nil : Task { await harness.player.next() }
        if !queued {
            try #require(await eventually { harness.client.getMixQueueContinuationCallCount == 1 })
        }
        harness.client.accountsListResponse = AccountsListResponse(
            googleEmail: sameOwner ? "first@example.test" : "second@example.test",
            accounts: [sameOwner ? MockUserAccountData.primaryAccount : primary]
        )
        await accounts.fetchAccounts()
        await accounts.waitForSessionPin()
        await gate.open()
        if queued {
            await NowPlayingManager.handleMusic(.nextPrevious(direction: .forward), issuedAt: issued, player: harness.player, usesSkipStyle: false)
        }
        await next?.value
        #expect(harness.client.getMixQueueContinuationCallCount == (queued && !sameOwner ? 0 : 1))
        #expect(harness.player.session.usesCookieFreeDataStore == !sameOwner)
        #expect(harness.player.currentTrack?.videoId == (sameOwner ? "b" : "a"))
        #expect(harness.player.queue.map(\.videoId) == (sameOwner ? ["a", "b"] : ["a"]))
    }

    @Test("A command captured before a newer native intent is stale when delivered")
    func capturedCommandCannotSupersedeNewerIntent() async {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        await harness.player.playQueue(Self.songs, startingAt: 0)
        let capturedAt = Self.now() - 1000

        await NowPlayingManager.handleMusic(.nextPrevious(direction: .forward), issuedAt: capturedAt, player: harness.player, usesSkipStyle: false)

        #expect(harness.player.currentTrack?.videoId == "current")
    }

    @Test("Remote toggles keep their capture time when delivered late")
    func remoteToggleTime() async {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let player = harness.player
        await player.playQueue(Self.songs, startingAt: 0)
        let capturedAt = player.musicPlaybackIntentIssuedAt.nextUp
        await NowPlayingManager.handleMusic(.togglePlayPause, issuedAt: capturedAt, player: player, usesSkipStyle: false)
        #expect(!player.binding.wantsPlayback)
        #expect(player.musicPlaybackIntentIssuedAt == capturedAt)
    }

    @Test("Commands captured together all apply in capture order")
    func queuedCommandsApplyInOrder() async {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        await harness.player.playQueue(Self.songs, startingAt: 0)
        let capturedAt = Self.now() + 1

        for offset in [0.0, 1] {
            await NowPlayingManager.handleMusic(
                .nextPrevious(direction: .forward), issuedAt: capturedAt + offset, player: harness.player, usesSkipStyle: false
            )
        }

        #expect(harness.player.currentTrack?.videoId == "last")
    }

    @Test("A pause delivered while a remote Next waits on radio keeps playback paused")
    func pauseSupersedesPendingNext() async {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let gate = AsyncGate()
        harness.client.radioQueueSongs["solo"] = PlayerHarness.songs("solo", "r1")
        harness.client.getRadioQueueGate = gate
        await harness.player.play(song: TestFixtures.makeSong(id: "solo", duration: 200))
        harness.confirm()

        let next = Task {
            await NowPlayingManager.handleMusic(.nextPrevious(direction: .forward), issuedAt: Self.now() + 1, player: harness.player, usesSkipStyle: false)
        }
        #expect(await eventually { harness.client.getRadioQueueVideoIds == ["solo"] })
        await NowPlayingManager.handleMusic(.pause, issuedAt: Self.now() + 2, player: harness.player, usesSkipStyle: false)
        await gate.open()
        await next.value

        #expect(harness.player.currentTrack?.videoId == "solo")
        #expect(harness.player.queue.isEmpty)
        #expect(!harness.player.binding.wantsPlayback)
    }

    @Test("Skip-style controls seek instead of changing tracks, except during ads")
    func skipStyleSeeks() async {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        await harness.player.playQueue(Self.songs, startingAt: 0)
        harness.confirm(progress: 30, duration: 180)

        await NowPlayingManager.handleMusic(.nextPrevious(direction: .forward), issuedAt: Self.now() + 1, player: harness.player, usesSkipStyle: true)
        #expect(harness.player.currentTrack?.videoId == "current")
        #expect(harness.player.progress == 45)

        harness.player.isShowingAd = true
        await NowPlayingManager.handleMusic(.absoluteSeek(position: 90), issuedAt: Self.now() + 2, player: harness.player, usesSkipStyle: true)
        #expect(harness.player.progress == 45)
    }
}
