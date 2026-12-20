import Foundation
import Testing
@testable import Kaset

@Suite("AppSource", .serialized, .tags(.model))
@MainActor
struct AppSourceTests {
    @Test("Identifiers are unique")
    func identifiersUnique() {
        let ids = AppSource.allCases.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test("Display names and icons are non-empty")
    func displayNamesAndIcons() {
        for source in AppSource.allCases {
            #expect(!source.displayName.isEmpty)
            #expect(!source.icon.isEmpty)
        }
    }

    @Test("Music is the first segment in the toggle order")
    func musicIsFirst() {
        #expect(AppSource.allCases.first == .music)
    }

    @Test("AppExperience raw values, identifiers, and display names")
    func appExperienceBasics() {
        for experience in AppExperience.allCases {
            #expect(AppExperience(rawValue: experience.rawValue) == experience)
            #expect(!experience.displayName.isEmpty)
        }
        let ids = AppExperience.allCases.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test("AppExperience source resolution and URL filtering")
    func appExperiencePolicies() {
        #expect(AppExperience.both.includesMusic)
        #expect(AppExperience.both.includesVideo)
        #expect(AppExperience.both.showsSourceToggle)
        #expect(AppExperience.both.resolvedSource(for: .music) == .music)
        #expect(AppExperience.both.resolvedSource(for: .video) == .video)
        #expect(AppExperience.both.allows(.song(videoId: "abc")))
        #expect(AppExperience.both.allows(.youtubeVideo(videoId: "xyz")))

        #expect(AppExperience.musicOnly.includesMusic)
        #expect(!AppExperience.musicOnly.includesVideo)
        #expect(!AppExperience.musicOnly.showsSourceToggle)
        #expect(AppExperience.musicOnly.resolvedSource(for: .video) == .music)
        #expect(AppExperience.musicOnly.allows(.song(videoId: "abc")))
        #expect(AppExperience.musicOnly.allows(.playlist(id: "PL1")))
        #expect(!AppExperience.musicOnly.allows(.youtubeVideo(videoId: "xyz")))

        #expect(!AppExperience.videoOnly.includesMusic)
        #expect(AppExperience.videoOnly.includesVideo)
        #expect(!AppExperience.videoOnly.showsSourceToggle)
        #expect(AppExperience.videoOnly.resolvedSource(for: .music) == .video)
        #expect(!AppExperience.videoOnly.allows(.song(videoId: "abc")))
        #expect(!AppExperience.videoOnly.allows(.album(id: "MPRE1")))
        #expect(AppExperience.videoOnly.allows(.youtubeVideo(videoId: "xyz")))
    }

    @Test("SettingsManager persists and reconciles appExperience and appSource")
    func settingsManagerReconcilesExperience() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        let fresh = isolated.make()
        #expect(fresh.appExperience == .both)
        #expect(fresh.appSource == .music)

        fresh.appSource = .video
        #expect(isolated.stored(.appSource) as? String == "video")

        isolated.set(AppExperience.videoOnly.rawValue, .appExperience)
        isolated.set(AppSource.music.rawValue, .appSource)
        #expect(isolated.make().appSource == .video)

        isolated.set(AppExperience.musicOnly.rawValue, .appExperience)
        isolated.set(AppSource.video.rawValue, .appSource)
        let manager = isolated.make()
        #expect(manager.appSource == .music)
        #expect(isolated.stored(.appSource) as? String == "music")
        manager.appSource = .video
        #expect(manager.appSource == .music)

        manager.appExperience = .videoOnly
        #expect(manager.appSource == .video)
        #expect(isolated.stored(.appExperience) as? String == "videoOnly")
        manager.appSource = .music
        #expect(manager.appSource == .video)

        manager.appExperience = .both
        manager.appSource = .music
        #expect(manager.appSource == .music)
    }

    @Test("Music follows account verification in Video-only mode without reloading the saved track", arguments: [false, true])
    func accountSwitchWhileMusicDisabled(switchFirst: Bool) async throws {
        let settings = SettingsManager.shared
        let original = (settings.appExperience, settings.appSource)
        let harness = PlayerHarness()
        defer {
            (settings.appExperience, settings.appSource) = original
            harness.tearDown()
        }
        let (auth, accounts) = try await harness.verifiedPlayback()
        let player = harness.player
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        harness.confirm(progress: 47)
        if switchFirst {
            auth.completeLogin(sapisid: "mock-rotated")
        }
        settings.appExperience = .videoOnly
        player.session.tearDownForExperienceChange()
        harness.web.reset()
        if !switchFirst {
            auth.completeLogin(sapisid: "mock-rotated")
        }
        #expect(player.session.usesCookieFreeDataStore)
        try #require(await eventually { accounts.verifiedAccountId == MockUserAccountData.brandAccountWithSigninURL.id })
        #expect(!player.session.usesCookieFreeDataStore)
        #expect(harness.web.loads.isEmpty)
        #expect(player.queue.isEmpty)

        settings.appExperience = .both
        player.session.resumeAfterExperienceChange()
        #expect(!player.session.usesCookieFreeDataStore)
        #expect(player.currentTrack?.videoId == "a")
        #expect(player.progress == 47)
    }

    @Test("Clearing a disabled music queue on session expiry keeps WebKit cookie-free until login")
    func expiredScopeWhileMusicDisabled() async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let (auth, accounts) = try await harness.verifiedPlayback()
        let session = harness.player.session
        await harness.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        session.tearDownForExperienceChange()
        auth.sessionExpired()
        #expect(accounts.currentAccountScopeID == nil)
        session.clearPlaybackForSignOut()
        session.preservesSavedSessionWhileDisabled = true
        session.resumeAfterExperienceChange()
        #expect(session.usesCookieFreeDataStore)
        #expect(harness.player.queue.isEmpty)

        auth.completeLogin(sapisid: "mock-restored")
        try #require(await eventually { accounts.verifiedAccountId != nil })
        #expect(!session.usesCookieFreeDataStore)
    }

    @Test("Session expiry during Guest Mode keeps WebKit cookie-free until a profile is confirmed")
    func expiredDuringGuestMode() async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let (auth, accounts) = try await harness.verifiedPlayback()
        let session = harness.player.session
        await auth.enterGuestMode()
        #expect(session.usesCookieFreeDataStore)
        auth.sessionExpired()
        #expect(auth.needsReauth)
        #expect(session.usesCookieFreeDataStore)

        auth.completeLogin(sapisid: "mock-restored")
        try #require(await eventually { accounts.verifiedAccountId != nil })
        #expect(!session.usesCookieFreeDataStore)
    }

    @Test("Tearing down for experience change preserves saved queue and latest progress across repeated empty saves")
    func experienceTeardownPreservesSavedSessionAcrossRepeatedSaves() {
        let player = PlayerService()
        let song = TestFixtures.makeSong(id: "preserve-session-song")
        player.playbackQueue = PlaybackQueue(songs: [song])
        player.session.save()
        player.progress = 47
        defer {
            player.session.clearPlaybackForSignOut()
        }

        player.session.tearDownForExperienceChange()
        #expect(player.session.preservesSavedSessionWhileDisabled)
        #expect(player.queue.isEmpty)

        player.session.save()
        player.session.save()

        player.session.resumeAfterExperienceChange()
        #expect(!player.session.preservesSavedSessionWhileDisabled)
        #expect(player.queue.map(\.videoId) == ["preserve-session-song"])
        #expect(player.progress == 47)
    }

    @Test("Sign-out clears saved playback session even after experience teardown")
    func signOutClearsSavedSessionAfterExperienceTeardown() {
        let player = PlayerService()
        let song = TestFixtures.makeSong(id: "signout-after-teardown")
        player.playbackQueue = PlaybackQueue(songs: [song])
        player.session.save()

        player.session.tearDownForExperienceChange()
        player.session.clearPlaybackForSignOut()

        let restored = PlayerService()
        #expect(!restored.session.restore())
        #expect(restored.queue.isEmpty)
    }

    @Test("Disabled-Music startup loads guest owner scope without restoring playback")
    func disabledMusicStartupPreservesGuestOwnerScope() {
        let player = PlayerService()
        let song = TestFixtures.makeSong(id: "guest-session-song")
        player.playbackQueue = PlaybackQueue(songs: [song])
        player.session.save(ownerScope: PersistedPlaybackSession.guestScope)
        defer {
            player.session.clearPlaybackForSignOut()
        }

        let startupPlayer = PlayerService()
        startupPlayer.session.loadOwnerScopeWithoutRestoring()
        #expect(startupPlayer.session.preservesSavedSessionWhileDisabled)
        #expect(startupPlayer.queue.isEmpty)
        #expect(startupPlayer.session.restoredOwnerScope == PersistedPlaybackSession.guestScope)

        startupPlayer.session.clearPlaybackForGuestStartup()
        startupPlayer.session.resumeAfterExperienceChange()
        #expect(startupPlayer.queue.map(\.videoId) == ["guest-session-song"])
    }
}
