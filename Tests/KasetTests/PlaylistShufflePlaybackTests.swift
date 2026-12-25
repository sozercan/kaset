import Foundation
import Testing
@testable import Kaset

@Suite("Playlist shuffle playback", .serialized, .tags(.service), .timeLimit(.minutes(1)))
@MainActor
struct PlaylistShufflePlaybackTests {
    @MainActor
    private final class EditedQueue {
        var ids: [UUID] = []
    }

    private let harness = PlayerHarness()
    private let playlist = TestFixtures.makePlaylist(id: "VLPL-shuffle")

    private var player: PlayerService {
        self.harness.player
    }

    private func songs(_ range: Range<Int>) -> [Song] {
        range.map { TestFixtures.makeSong(id: "song-\($0)", duration: 200) }
    }

    private func loadedViewModel(first: [Song], pages: [[Song]] = []) async -> PlaylistDetailViewModel {
        self.harness.client.playlistDetails[self.playlist.id] = PlaylistDetail(playlist: self.playlist, tracks: first, duration: nil)
        self.harness.client.playlistContinuationTracks[self.playlist.id] = pages
        let viewModel = PlaylistDetailViewModel(playlist: self.playlist, client: self.harness.client)
        await viewModel.load()
        return viewModel
    }

    private func shuffle(_ viewModel: PlaylistDetailViewModel) async {
        await PlaylistPlaybackActions.shuffleLoadedPlaylist(viewModel, playerService: self.player) { $0.tracks.filter(\.isPlayable) }.value
    }

    @Test("Shuffle Play starts on the first song of the shuffled order")
    func startsOnShuffledFirstSong() async {
        defer { self.harness.tearDown() }
        let songs = self.songs(0 ..< 40)
        let viewModel = await self.loadedViewModel(first: songs)

        await self.shuffle(viewModel)

        let queued = self.player.queue.map(\.videoId)
        #expect(queued != songs.map(\.videoId))
        #expect(Set(queued) == Set(songs.map(\.videoId)))
        #expect(self.player.currentIndex == 0)
        #expect(self.harness.load?.videoId == queued.first)
    }

    @Test("Shuffle Play leaves the shuffle setting alone, so Play still follows the playlist")
    func keepsShuffleSetting() async {
        defer { self.harness.tearDown() }
        let songs = self.songs(0 ..< 10)
        let viewModel = await self.loadedViewModel(first: songs)

        await self.shuffle(viewModel)
        #expect(self.player.shuffleMode == .off)

        await self.player.playQueue(songs, startingAt: 0)
        #expect(self.player.queue.map(\.videoId) == songs.map(\.videoId))
    }

    @Test("Songs that load later are mixed into what is up next, not added at the end")
    func mixesInLaterPages() async {
        defer { self.harness.tearDown() }
        let first = self.songs(0 ..< 30)
        let later = self.songs(30 ..< 60)
        let viewModel = await self.loadedViewModel(first: first, pages: [later])

        await self.shuffle(viewModel)

        let queued = self.player.queue.map(\.videoId)
        #expect(queued.count == 60)
        #expect(Set(queued) == Set((first + later).map(\.videoId)))
        #expect(self.harness.load?.videoId == queued.first)
        #expect(!Set(queued.prefix(30)).isDisjoint(with: later.map(\.videoId)))
    }

    @Test("A queue changed while songs load keeps its order, with the later songs shuffled in after it")
    func keepsQueueEditsMadeWhileLoading() async {
        defer { self.harness.tearDown() }
        let later = self.songs(10 ..< 50)
        let viewModel = await self.loadedViewModel(first: self.songs(0 ..< 10), pages: [later])
        let player = self.player
        let edited = EditedQueue()
        self.harness.client.beforePlaylistContinuationReturn = { @MainActor _ in
            player.queueEditor.insertNextInQueue([TestFixtures.makeSong(id: "requested")])
            edited.ids = player.queueEntries.map(\.id)
        }

        await self.shuffle(viewModel)

        #expect(self.player.queue[safe: 1]?.videoId == "requested")
        #expect(Array(self.player.queueEntries.map(\.id).prefix(11)) == edited.ids)
        let added = self.player.queue.dropFirst(11).map(\.videoId)
        #expect(Set(added) == Set(later.map(\.videoId)))
        #expect(added != later.map(\.videoId))
    }

    @Test("Shuffle Play skips unavailable songs and does nothing when none can play")
    func skipsUnavailableSongs() async {
        defer { self.harness.tearDown() }
        let unavailable = Song(id: "gone", title: "Gone", artists: [], videoId: "gone", isPlayable: false)

        await self.shuffle(self.loadedViewModel(first: [unavailable]))
        #expect(self.player.queue.isEmpty)
        #expect(self.harness.load == nil)

        await self.shuffle(self.loadedViewModel(first: [unavailable] + self.songs(0 ..< 3)))
        #expect(Set(self.player.queue.map(\.videoId)) == ["song-0", "song-1", "song-2"])
    }
}
