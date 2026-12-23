import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct PendingPlaylistPlaybackTests {
    var mockClient = MockYTMusicClient()

    @Test("Playlist playback continuation auth uses loaded ownership")
    func playlistPlaybackContinuationAuthUsesLoadedOwnership() async {
        let routePlaylist = TestFixtures.makePlaylist(
            id: "VL-owned-playlist",
            title: "Owned Playlist",
            canDelete: false
        )
        let loadedPlaylist = TestFixtures.makePlaylist(
            id: routePlaylist.id,
            title: routePlaylist.title,
            canDelete: true
        )
        let initial = Song(id: "initial", title: "Initial", artists: [], videoId: "initial")
        let continuation = Song(id: "continuation", title: "Continuation", artists: [], videoId: "continuation")
        self.mockClient.playlistDetails[routePlaylist.id] = TrackCollectionDetail(
            playlist: loadedPlaylist,
            tracks: [initial],
            duration: nil
        )
        self.mockClient.playlistContinuationTracks[routePlaylist.id] = [[continuation]]
        let playerService = PlayerService()

        PlaylistPlaybackActions.playPlaylist(
            routePlaylist,
            client: self.mockClient,
            playerService: playerService
        )
        await self.awaitQueueCount(2, in: playerService)

        #expect(self.mockClient.getPlaylistContinuationRequiresAuthFlags == [true])
    }

    @Test("Pending playlist playback is discarded after guest privacy boundary")
    func pendingPlaylistPlaybackDiscardedAfterGuestPrivacyBoundary() async {
        let playlist = TestFixtures.makePlaylist(id: "VL-delayed-playlist", title: "Delayed Playlist")
        self.mockClient.getPlaylistDelay = .milliseconds(150)
        self.mockClient.playlistDetails[playlist.id] = TrackCollectionDetail(
            playlist: playlist,
            tracks: [Song(id: "initial", title: "Initial", artists: [], videoId: "initial")],
            duration: nil
        )
        let playerService = PlayerService()

        PlaylistPlaybackActions.playPlaylist(
            playlist,
            client: self.mockClient,
            playerService: playerService
        )
        try? await Task.sleep(for: .milliseconds(30))
        playerService.session.clearPlaybackForGuestStartup()
        try? await Task.sleep(for: .milliseconds(250))

        #expect(playerService.queue.isEmpty)
        #expect(playerService.currentTrack == nil)
    }

    @Test("A delayed playlist cannot replace a newer direct queue")
    func delayedPlaylistCannotReplaceNewerQueue() async {
        let playlist = TestFixtures.makePlaylist(id: "VL-delayed-intent", title: "Delayed")
        let requestStarted = AsyncGate()
        let releaseRequest = AsyncGate()
        let staleSong = Song(id: "stale", title: "Stale", artists: [], videoId: "stale")
        self.mockClient.playlistDetails[playlist.id] = TrackCollectionDetail(
            playlist: playlist,
            tracks: [staleSong],
            duration: nil
        )
        self.mockClient.beforeGetPlaylistReturn = { _ in
            await requestStarted.open()
            await releaseRequest.wait()
        }
        let playerService = PlayerService()

        let playlistTask = PlaylistPlaybackActions.playPlaylist(
            playlist,
            client: self.mockClient,
            playerService: playerService
        )
        await requestStarted.wait()
        let replacement = Song(
            id: "replacement",
            title: "Replacement",
            artists: [],
            videoId: "replacement"
        )
        await playerService.playQueue([replacement], startingAt: 0)
        let replacementEntryIDs = playerService.queueEntries.map(\.id)

        await releaseRequest.open()
        await playlistTask.value

        #expect(playerService.queue == [replacement])
        #expect(playerService.queueEntries.map(\.id) == replacementEntryIDs)
        #expect(playerService.currentTrack?.videoId == replacement.videoId)
    }

    @Test("Playlist continuations preserve authored duplicate songs")
    func playlistContinuationsPreserveAuthoredDuplicates() async {
        let playlist = TestFixtures.makePlaylist(id: "VL-duplicates", title: "Duplicates")
        let first = Song(id: "repeat-1", title: "Repeat", artists: [], videoId: "repeat")
        let duplicate = Song(id: "repeat-2", title: "Repeat Again", artists: [], videoId: "repeat")
        self.mockClient.playlistDetails[playlist.id] = TrackCollectionDetail(
            playlist: playlist,
            tracks: [first],
            duration: nil
        )
        self.mockClient.playlistContinuationTracks[playlist.id] = [[duplicate]]
        let playerService = PlayerService()

        PlaylistPlaybackActions.playPlaylist(
            playlist,
            client: self.mockClient,
            playerService: playerService
        )
        await self.awaitQueueCount(2, in: playerService)

        #expect(playerService.queue.map(\.videoId) == ["repeat", "repeat"])
        #expect(playerService.queue.map(\.title) == ["Repeat", "Repeat Again"])
    }

    func awaitQueueCount(_ expectedCount: Int, in playerService: PlayerService) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(1))

        while playerService.queue.count != expectedCount {
            guard clock.now < deadline else { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}
