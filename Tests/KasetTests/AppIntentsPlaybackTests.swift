import Foundation
import Testing
@testable import Kaset

@Suite("App Intents playback", .serialized, .tags(.service))
@MainActor
struct AppIntentsPlaybackTests {
    @Test("Playback fails with not ready when a cold launch does not finish startup")
    func playbackTimesOutBeforeStartup() async {
        let environment = AppIntentsHarness.Environment()
        let bridge = AppIntentsHarness.makeBridge(environment: environment, startupComplete: false)

        await #expect(throws: AppIntentsError.notReady) {
            try await bridge.play(song: TestFixtures.makeSong(id: "cold"))
        }
        #expect(environment.showMainWindowCount == 0)
    }

    @Test("Liked Music requires a personal account and does not bring the window forward")
    func likedMusicRequiresSignIn() async {
        let environment = AppIntentsHarness.Environment()
        let bridge = AppIntentsHarness.makeBridge(environment: environment)

        await #expect(throws: AppIntentsError.signInRequired) {
            try await bridge.play(playlist: LikedMusicPlaylist.playlist)
        }
        #expect(environment.showMainWindowCount == 0)
    }

    @Test("Playing a playlist returns once it starts, while the rest pages in")
    func playlistReturnsBeforePaging() async throws {
        AppIntentsHarness.resetSingletonPlayer()
        defer { AppIntentsHarness.resetSingletonPlayer() }
        let client = MockYTMusicClient()
        let playlist = TestFixtures.makePlaylist(id: "VL-long", title: "Long")
        client.playlistDetails[playlist.id] = PlaylistDetail(
            playlist: playlist,
            tracks: TestFixtures.makeSongs(count: 2),
            duration: nil
        )
        client.playlistContinuationTracks[playlist.id] = [["more-1", "more-2"].map { TestFixtures.makeSong(id: $0) }]
        let releaseContinuation = AsyncGate()
        client.beforePlaylistContinuationReturn = { _ in await releaseContinuation.wait() }
        let safetyRelease = Task {
            try? await Task.sleep(for: .seconds(2))
            await releaseContinuation.open()
        }
        defer { safetyRelease.cancel() }
        let player = PlayerService()
        let bridge = AppIntentsHarness.makeBridge(playerService: player, client: client)

        try await bridge.play(playlist: playlist)

        #expect(player.queue.map(\.videoId) == ["video-0", "video-1"])
        await releaseContinuation.open()
    }

    @Test("A playlist that fails to load reports failure")
    func playlistLoadFailureIsReported() async {
        let client = MockYTMusicClient()
        client.getPlaylistError = URLError(.notConnectedToInternet)
        let bridge = AppIntentsHarness.makeBridge(client: client)

        await #expect(throws: AppIntentsError.playbackFailed(title: "Offline Mix")) {
            try await bridge.play(playlist: TestFixtures.makePlaylist(id: "VL-offline", title: "Offline Mix"))
        }
    }

    @Test("An album with nothing playable reports failure")
    func unavailableAlbumIsReported() async {
        let client = MockYTMusicClient()
        let album = TestFixtures.makeAlbum(id: "MPREb_unavailable", title: "Unavailable")
        client.playlistDetails[album.id] = PlaylistDetail(
            playlist: TestFixtures.makePlaylist(id: album.id, title: album.title),
            tracks: [Song(id: "blocked", title: "Blocked", artists: [], videoId: "blocked", isPlayable: false)],
            duration: nil
        )
        let player = PlayerService()
        let bridge = AppIntentsHarness.makeBridge(playerService: player, client: client)

        await #expect(throws: AppIntentsError.playbackFailed(title: "Unavailable")) {
            try await bridge.play(album: album)
        }
        #expect(player.queue.isEmpty)
    }

    @Test("An album starts at its first playable track")
    func albumStartsAtFirstPlayableTrack() async throws {
        AppIntentsHarness.resetSingletonPlayer()
        defer { AppIntentsHarness.resetSingletonPlayer() }
        let client = MockYTMusicClient()
        let album = TestFixtures.makeAlbum(id: "MPREb_partial", title: "Partial")
        client.playlistDetails[album.id] = PlaylistDetail(
            playlist: TestFixtures.makePlaylist(id: album.id, title: album.title),
            tracks: [
                Song(id: "blocked", title: "Blocked", artists: [], videoId: "blocked", isPlayable: false),
                TestFixtures.makeSong(id: "playable"),
            ],
            duration: nil
        )
        let player = PlayerService()
        let bridge = AppIntentsHarness.makeBridge(playerService: player, client: client)

        try await bridge.play(album: album)

        #expect(player.queue.map(\.videoId) == ["blocked", "playable"])
        #expect(player.currentTrack?.videoId == "playable")
    }

    @Test("A song known to be unavailable keeps that through its entity and is not played")
    func unavailableSongIsRejected() async {
        let environment = AppIntentsHarness.Environment()
        let bridge = AppIntentsHarness.makeBridge(environment: environment)
        let blocked = Song(id: "blocked", title: "Blocked", artists: [], videoId: "blocked", isPlayable: false)
        let entitySong = SongEntity(song: blocked).song
        #expect(!entitySong.isPlayable)

        await #expect(throws: AppIntentsError.playbackFailed(title: "Blocked")) {
            try await bridge.play(song: entitySong)
        }
        #expect(environment.showMainWindowCount == 0)
    }

    @Test("A saved song outside the queue is looked up on YouTube Music")
    func savedSongLookup() async {
        let client = MockYTMusicClient()
        client.songResponses["saved"] = TestFixtures.makeSong(id: "saved", title: "Saved Song")
        let bridge = AppIntentsHarness.makeBridge(client: client)

        #expect(await bridge.song(videoId: "saved")?.title == "Saved Song")

        client.getSongErrors = [URLError(.notConnectedToInternet)]
        #expect(await bridge.song(videoId: "offline") == nil)
    }

    @Test("Library changes are published once per distinct snapshot")
    func libraryPublishesChanges() {
        let environment = AppIntentsHarness.Environment()
        let bridge = AppIntentsHarness.makeBridge(environment: environment)
        let library = AppIntentsLibrary(playlists: [TestFixtures.makePlaylist()], albums: [])

        bridge.updateLibrary(.empty)
        bridge.updateLibrary(library)
        bridge.updateLibrary(library)

        #expect(environment.publishedLibraries == [.empty, library])
        #expect(bridge.library == library)
    }

    @Test("Only playable Library items are offered")
    func libraryFiltersUnplayableItems() {
        let uploads = TestFixtures.makePlaylist(id: Playlist.uploadedSongsBrowseID, title: "Uploads")
        let playlist = TestFixtures.makePlaylist(id: "PL-mix", title: "Mix")
        let album = TestFixtures.makeAlbum(id: "MPREb_album")
        let inlineAlbum = TestFixtures.makeAlbum(id: UUID().uuidString)
        let library = AppIntentsLibrary(playlists: [uploads, playlist], albums: [album, inlineAlbum])

        #expect(library.playablePlaylists.map(\.id) == ["PL-mix"])
        #expect(library.playableAlbums.map(\.id) == ["MPREb_album"])
    }

    @Test("Music intents reject playback and return empty searches when Music is disabled")
    func musicDisabledRejectsPlaybackAndSearch() async throws {
        let environment = AppIntentsHarness.Environment()
        environment.isMusicEnabled = false
        let client = MockYTMusicClient()
        let bridge = AppIntentsHarness.makeBridge(client: client, environment: environment)

        await #expect(throws: AppIntentsError.musicDisabled) {
            try await bridge.play(song: TestFixtures.makeSong(id: "disabled-song"))
        }
        await #expect(throws: AppIntentsError.musicDisabled) {
            try await bridge.playSearchResult(for: "test")
        }
        await #expect(throws: AppIntentsError.musicDisabled) {
            try await bridge.play(playlist: LikedMusicPlaylist.playlist)
        }
        #expect(try await bridge.searchSongs(matching: "test").isEmpty)
        #expect(try await bridge.searchPlaylists(matching: "test").isEmpty)
        #expect(try await bridge.searchAlbums(matching: "test").isEmpty)
        #expect(await bridge.song(videoId: "disabled-song") == nil)
        #expect(environment.showMainWindowCount == 0)
    }

    @Test("Music intents recheck availability if Music is disabled while waiting for startup")
    func musicDisabledDuringStartupWaitRejectsPlayback() async {
        let environment = AppIntentsHarness.Environment()
        let bridge = AppIntentsHarness.makeBridge(environment: environment, startupComplete: false)
        bridge.startupTimeout = .seconds(5)

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            environment.isMusicEnabled = false
            bridge.markStartupComplete()
        }

        await #expect(throws: AppIntentsError.musicDisabled) {
            try await bridge.play(song: TestFixtures.makeSong(id: "disabled-mid-wait"))
        }
        #expect(environment.showMainWindowCount == 0)
    }
}
