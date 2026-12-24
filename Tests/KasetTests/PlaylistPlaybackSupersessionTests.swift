import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct PlaylistPlaybackSupersessionTests {
    var mockClient = MockYTMusicClient()

    @Test("Playlist playback starts before continuation loading completes")
    func playlistPlaybackStartsBeforeContinuationLoadingCompletes() async {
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
        self.mockClient.playlistDetails[playlist.id] = TrackCollectionDetail(
            playlist: playlist,
            tracks: [initial],
            duration: nil
        )
        self.mockClient.playlistContinuationTracks[playlist.id] = [[continuation]]
        self.mockClient.playlistContinuationDelay = .milliseconds(250)
        let playerService = PlayerService()

        PlaylistPlaybackActions.playPlaylist(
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

    @Test("A later playlist selection supersedes an earlier pending mix request")
    func laterPlaylistSupersedesPendingMixRequest() async {
        let mixGate = AsyncGate()
        let mixSong = TestFixtures.makeSong(id: "mix-song")
        let playlistSong = TestFixtures.makeSong(id: "playlist-song")
        let playlist = TestFixtures.makePlaylist(id: "VL-latest", title: "Latest Playlist")
        self.mockClient.mixQueueGate = mixGate
        self.mockClient.mixQueueResult = RadioQueueResult(songs: [mixSong], continuationToken: nil)
        self.mockClient.playlistDetails[playlist.id] = TrackCollectionDetail(
            playlist: playlist,
            tracks: [playlistSong],
            duration: nil
        )
        let playerService = PlayerService()
        playerService.setYTMusicClient(self.mockClient)

        let mixTask = Task { @MainActor in
            await playerService.playWithMix(playlistId: "RDEM-test", startVideoId: nil)
        }
        await self.waitUntilMixRequestStarts()

        PlaylistPlaybackActions.playPlaylist(
            playlist,
            client: self.mockClient,
            playerService: playerService
        )
        await self.awaitQueueCount(1, in: playerService)
        #expect(playerService.currentTrack?.videoId == playlistSong.videoId)

        await mixGate.open()
        await mixTask.value

        #expect(playerService.queue.map(\.videoId) == [playlistSong.videoId])
        #expect(playerService.currentTrack?.videoId == playlistSong.videoId)
    }

    @Test("Manual Next supersedes a pending playlist request")
    func manualNextSupersedesPendingPlaylistRequest() async {
        let gate = AsyncGate()
        let playlist = TestFixtures.makePlaylist(id: "VL-pending-next", title: "Pending")
        let requestedSong = TestFixtures.makeSong(id: "requested-song")
        let currentQueue = TestFixtures.makeSongs(count: 3)
        self.mockClient.getPlaylistGate = gate
        self.mockClient.playlistDetails[playlist.id] = TrackCollectionDetail(
            playlist: playlist,
            tracks: [requestedSong],
            duration: nil
        )
        let playerService = PlayerService()
        await playerService.playQueue(currentQueue, startingAt: 0)

        let pendingTask = PlaylistPlaybackActions.playPlaylist(
            playlist,
            client: self.mockClient,
            playerService: playerService
        )
        await self.waitUntilPlaylistRequestStarts(id: playlist.id)

        await playerService.next()
        await gate.open()
        await pendingTask.value

        #expect(playerService.queue.map(\.videoId) == currentQueue.map(\.videoId))
        #expect(playerService.currentIndex == 1)
        #expect(playerService.currentTrack?.videoId == currentQueue[1].videoId)
    }

    @Test("Manual Previous supersedes a pending playlist request")
    func manualPreviousSupersedesPendingPlaylistRequest() async {
        let gate = AsyncGate()
        let playlist = TestFixtures.makePlaylist(id: "VL-pending-previous", title: "Pending")
        let requestedSong = TestFixtures.makeSong(id: "requested-song")
        let currentQueue = TestFixtures.makeSongs(count: 3)
        self.mockClient.getPlaylistGate = gate
        self.mockClient.playlistDetails[playlist.id] = TrackCollectionDetail(
            playlist: playlist,
            tracks: [requestedSong],
            duration: nil
        )
        let playerService = PlayerService()
        await playerService.playQueue(currentQueue, startingAt: 1)

        let pendingTask = PlaylistPlaybackActions.playPlaylist(
            playlist,
            client: self.mockClient,
            playerService: playerService
        )
        await self.waitUntilPlaylistRequestStarts(id: playlist.id)

        await playerService.previous()
        await gate.open()
        await pendingTask.value

        #expect(playerService.queue.map(\.videoId) == currentQueue.map(\.videoId))
        #expect(playerService.currentIndex == 0)
        #expect(playerService.currentTrack?.videoId == currentQueue[0].videoId)
    }

    func awaitQueueCount(_ expectedCount: Int, in playerService: PlayerService) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(1))

        while playerService.queue.count != expectedCount {
            guard clock.now < deadline else { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func waitUntilMixRequestStarts() async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(1))
        while self.mockClient.getMixQueueCallCount == 0 {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for mix request")
                return
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func waitUntilPlaylistRequestStarts(id: PlaylistID) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(1))
        while !self.mockClient.getPlaylistIds.contains(id) {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for playlist request")
                return
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}
