import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct SongActionsHelperTests {
    let mockClient = MockYTMusicClient()

    private func awaitQueueCount(_ expectedCount: Int, in playerService: PlayerService) async {
        let deadline = ContinuousClock.now + .seconds(1)
        while playerService.queue.count != expectedCount, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("Add to Library does not remove an already-saved song")
    func addToLibraryDoesNotToggleSavedSong() async {
        let playerService = PlayerService()
        let authService = AuthService(webKitManager: MockWebKitManager())
        authService.completeLogin(sapisid: "REDACTED")
        playerService.setAuthService(authService)
        playerService.setYTMusicClient(self.mockClient)
        let song = Song(
            id: "already-saved",
            title: "Already Saved",
            artists: [],
            videoId: "already-saved",
            libraryMembership: .saved,
            feedbackTokens: FeedbackTokens(add: nil, remove: "mock-token")
        )
        self.mockClient.songResponses[song.videoId] = song

        await playerService.library.addToLibrary(song: song).value
        try? await Task.sleep(for: .milliseconds(25))

        #expect(playerService.currentTrack == nil)
        #expect(!self.mockClient.editSongLibraryStatusCalled)
    }

    @Test("canQuickPlayPlaylist rejects mood category browse IDs")
    func canQuickPlayPlaylistRejectsMoodCategories() {
        let playlist = TestFixtures.makePlaylist(id: "VL-test-playlist")
        let moodCategory = TestFixtures.makePlaylist(id: "FEmusic_moods_and_genres_category_test")

        #expect(SongActionsHelper.canQuickPlayPlaylist(playlist))
        #expect(!SongActionsHelper.canQuickPlayPlaylist(moodCategory))
    }

    @Test("playPlaylist filters unavailable initial and continuation tracks before queueing")
    func playPlaylistFiltersUnavailableTracks() async {
        let playlist = TestFixtures.makePlaylist(id: "VL-test-playlist", title: "Test Playlist")
        let song = { (id: String, isPlayable: Bool) in
            Song(id: id, title: id, artists: [], videoId: id, isPlayable: isPlayable)
        }
        let playable = song("playable", true)
        let playableContinuation = song("playable-continuation", true)
        self.mockClient.playlistDetails[playlist.id] = PlaylistDetail(
            playlist: playlist,
            tracks: [song("unavailable-first", false), playable],
            duration: nil
        )
        self.mockClient.playlistContinuationTracks[playlist.id] = [
            [song("unavailable-continuation", false), playableContinuation],
        ]
        self.mockClient.playlistAllTracks[playlist.id] = [
            song("unavailable-first", true),
            playable,
            song("unavailable-continuation", true),
            playableContinuation,
        ]
        let playerService = PlayerService()

        SongActionsHelper.playPlaylist(
            playlist,
            client: self.mockClient,
            playerService: playerService
        )
        await self.awaitQueueCount(2, in: playerService)

        #expect(playerService.queue.map(\.videoId) == ["playable", "playable-continuation"])
        #expect(playerService.currentTrack?.videoId == "playable")
        #expect(playerService.queue.first?.thumbnailURL == playlist.thumbnailURL)
    }

    @Test("playPlaylist starts playback before loading continuations")
    func playPlaylistStartsBeforeContinuations() async {
        let playlist = TestFixtures.makePlaylist(id: "VL-test-playlist", title: "Test Playlist")
        let initial = Song(
            id: "initial",
            title: "Initial",
            artists: [],
            videoId: "initial"
        )
        let continuation = Song(
            id: "continuation",
            title: "Continuation",
            artists: [],
            videoId: "continuation"
        )
        self.mockClient.playlistDetails[playlist.id] = PlaylistDetail(
            playlist: playlist,
            tracks: [initial],
            duration: nil
        )
        self.mockClient.playlistContinuationTracks[playlist.id] = [[continuation]]
        self.mockClient.playlistContinuationDelay = .milliseconds(250)
        let playerService = PlayerService()

        SongActionsHelper.playPlaylist(
            playlist,
            client: self.mockClient,
            playerService: playerService
        )
        await self.awaitQueueCount(1, in: playerService)

        #expect(playerService.currentTrack?.videoId == "initial")
        #expect(playerService.queue.map(\.videoId) == ["initial"])

        await self.awaitQueueCount(2, in: playerService)
        #expect(playerService.queue.map(\.videoId) == ["initial", "continuation"])
    }

    @Test("playPlaylist discards continuations after queue replacement")
    func playPlaylistDiscardsContinuationsAfterQueueReplacement() async {
        let playlist = TestFixtures.makePlaylist(id: "VL-test-playlist", title: "Test Playlist")
        let initial = Song(
            id: "initial",
            title: "Initial",
            artists: [],
            videoId: "initial"
        )
        let continuation = Song(
            id: "continuation",
            title: "Continuation",
            artists: [],
            videoId: "continuation"
        )
        let replacement = Song(
            id: "replacement",
            title: "Replacement",
            artists: [],
            videoId: "replacement"
        )
        self.mockClient.playlistDetails[playlist.id] = PlaylistDetail(
            playlist: playlist,
            tracks: [initial],
            duration: nil
        )
        self.mockClient.playlistContinuationTracks[playlist.id] = [[continuation]]
        self.mockClient.playlistContinuationDelay = .milliseconds(250)
        let playerService = PlayerService()

        SongActionsHelper.playPlaylist(
            playlist,
            client: self.mockClient,
            playerService: playerService
        )
        await self.awaitQueueCount(1, in: playerService)

        await playerService.playQueue([replacement], startingAt: 0)
        let deadline = ContinuousClock.now + .seconds(1)
        while self.mockClient.getPlaylistContinuationReturnCount < 1, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }

        #expect(playerService.queue.map(\.videoId) == ["replacement"])
    }
}
