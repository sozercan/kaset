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

    private var hasSuggestions: Bool {
        self.player.queueEntries.contains { $0.source == .suggested }
    }

    private func enableSmartShuffle(suggestingFor songs: [Song]) {
        self.player.smartShuffleConfig = { SmartShuffle.Config(isEnabled: true, suggestEveryN: 2, burst: 1, suggestionsAhead: 3) }
        self.player.shuffleMode = .smart
        for song in songs {
            self.harness.client.radioQueueSongs[song.videoId] = [TestFixtures.makeSong(id: "suggested-\(song.videoId)")]
        }
    }

    @Test("Filtered playback uses only matching occurrences even with Smart Shuffle", arguments: [false, true])
    func filteredQueue(shuffle: Bool) async {
        defer { self.harness.tearDown() }
        let matches = PlayerHarness.songs("a", "b", "a", "d")
        self.enableSmartShuffle(suggestingFor: matches)
        await PlaylistPlaybackActions.playMatches(matches, startingAt: 1, shuffled: shuffle, playerService: self.player).value
        #expect(self.player.queue.map(\.videoId).sorted() == ["a", "a", "b", "d"])
        #expect(!self.hasSuggestions)
        if !shuffle { #expect(self.player.currentTrack?.videoId == "b") }
    }

    @Test("A repeated cursor can be retried from fresh playlist data", arguments: [false, true])
    func retryRepeatedCursor(beforePlayback: Bool) async throws {
        defer { self.harness.tearDown() }
        let model = await self.loadedViewModel(first: self.songs(0 ..< 2), pages: [self.songs(2 ..< 4), self.songs(4 ..< 6)])
        let client = self.harness.client
        let repeated = PlaylistContinuationResponse(tracks: self.songs(2 ..< 4), continuationToken: "mock-playlist-continuation|VLPL-shuffle|0")
        client.forcedPlaylistContinuationResponses = [repeated, repeated]
        if beforePlayback { await model.loadAllRemaining() }
        await self.shuffle(model)
        try #require(model.paginationInterrupted && self.player.queueLoader.canRetry)
        let original = self.player.queueEntries.map(\.id)
        #expect(original.count == 4)
        await self.player.queueLoader.retryLoading()
        #expect(client.getPlaylistIds.count == 2)
        #expect(self.player.queueEntries.map(\.id) == original)
        try #require(self.player.queueLoader.canRetry)
        await self.player.queueLoader.retryLoading()
        #expect(client.getPlaylistIds.count == 3)
        #expect(self.player.queueEntries.prefix(4).map(\.id) == original)
        #expect(self.player.queue.map(\.videoId).sorted() == self.songs(0 ..< 6).map(\.videoId))
        #expect(!self.player.queueLoader.canRetry)
    }

    @Test("Retry adds only missing shuffled tracks after a later page fails")
    func retryIncompleteShuffle() async throws {
        defer { self.harness.tearDown() }
        let model = await self.loadedViewModel(first: self.songs(0 ..< 2), pages: [self.songs(2 ..< 4), self.songs(4 ..< 6)])
        let client = self.harness.client
        client.beforePlaylistContinuationReturn = { @MainActor _ in
            if client.getPlaylistContinuationCallCount == 2 { client.shouldThrowError = URLError(.notConnectedToInternet) }
        }
        await self.shuffle(model)
        client.beforePlaylistContinuationReturn = nil
        client.shouldThrowError = nil
        try #require(self.player.queueLoader.canRetry)
        let started = self.player.currentTrack?.videoId
        #expect(self.player.queue.count == 4)
        self.player.queueEditor.insertNextInQueue(PlayerHarness.songs("requested"))
        let edited = self.player.queueEntries.map(\.id)
        client.getPlaylistError = URLError(.notConnectedToInternet)
        try #require(await !model.refresh())
        let requests = client.getPlaylistIds.count
        await self.player.queueLoader.retryLoading()
        #expect(client.getPlaylistIds.count == requests + 1)
        #expect(self.player.queueEntries.map(\.id) == edited)
        try #require(self.player.queueLoader.canRetry)
        client.getPlaylistError = nil
        await self.player.queueLoader.retryLoading()
        #expect(self.player.queueEntries.prefix(edited.count).map(\.id) == edited)
        #expect(self.player.queue.map(\.videoId).sorted() == ["requested"] + self.songs(0 ..< 6).map(\.videoId))
        #expect(self.player.currentTrack?.videoId == started)
        #expect(!self.player.queueLoader.canRetry)
        #expect(self.player.playbackQueue.excludesSuggestions)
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

    @Test("With shuffle on, songs already played while the rest load stay behind the current one")
    func keepsPlayedSongsWhenShuffleIsOn() async {
        defer { self.harness.tearDown() }
        self.player.shuffleMode = .on
        let later = self.songs(10 ..< 50)
        let viewModel = await self.loadedViewModel(first: self.songs(0 ..< 10), pages: [later])
        let player = self.player
        let played = EditedQueue()
        self.harness.client.beforePlaylistContinuationReturn = { @MainActor _ in
            await player.next()
            await player.next()
            played.ids = player.queueEntries.prefix(3).map(\.id)
        }

        await self.shuffle(viewModel)

        #expect(self.player.currentIndex == 2)
        #expect(Array(self.player.queueEntries.prefix(3).map(\.id)) == played.ids)
        #expect(self.player.queue.count == 50)
        #expect(!Set(self.player.queue[3 ..< 10].map(\.videoId)).isSubset(of: self.songs(0 ..< 10).map(\.videoId)))
    }

    @Test("With shuffle on, Play Next while songs load stays next")
    func keepsPlayNextWhenShuffleIsOn() async {
        defer { self.harness.tearDown() }
        self.player.shuffleMode = .on
        let viewModel = await self.loadedViewModel(first: self.songs(0 ..< 10), pages: [self.songs(10 ..< 50)])
        let player = self.player
        let edited = EditedQueue()
        self.harness.client.beforePlaylistContinuationReturn = { @MainActor _ in
            player.queueEditor.insertNextInQueue([TestFixtures.makeSong(id: "requested")])
            edited.ids = player.queueEntries.map(\.id)
        }

        await self.shuffle(viewModel)

        #expect(self.player.queue[safe: 1]?.videoId == "requested")
        #expect(Array(self.player.queueEntries.map(\.id).prefix(11)) == edited.ids)
        #expect(self.player.queue.count == 51)
    }

    @Test("Smart Shuffle adds nothing to a Shuffle Play queue until it is turned on again", arguments: [false, true])
    func excludesSmartShuffleSuggestions(hasLaterPage: Bool) async {
        defer { self.harness.tearDown() }
        self.enableSmartShuffle(suggestingFor: self.songs(0 ..< 20))
        let viewModel = await self.loadedViewModel(first: self.songs(0 ..< 10), pages: hasLaterPage ? [self.songs(10 ..< 20)] : [])

        await self.shuffle(viewModel)
        #expect(!self.hasSuggestions)
        #expect(self.player.shuffleMode == .smart)

        await self.player.next()
        await self.player.queueLoader.fillSmartWindow()
        #expect(!self.hasSuggestions)

        self.player.queueEditor.setShuffleMode(.off)
        self.player.queueEditor.setShuffleMode(.smart)
        await self.player.queueLoader.fillSmartWindow()
        #expect(self.hasSuggestions)
    }

    @Test("Playing something else after Shuffle Play brings Smart Shuffle suggestions back")
    func suggestionsReturnForNextQueue() async {
        defer { self.harness.tearDown() }
        let songs = self.songs(0 ..< 10)
        self.enableSmartShuffle(suggestingFor: songs)
        await self.shuffle(self.loadedViewModel(first: songs))
        #expect(!self.hasSuggestions)

        await self.player.playQueue(songs, startingAt: 0)
        #expect(self.hasSuggestions)
    }

    @Test("A restored Shuffle Play queue still excludes suggestions")
    func restoredQueueExcludesSuggestions() async throws {
        defer { self.harness.tearDown() }
        let songs = self.songs(0 ..< 10)
        self.enableSmartShuffle(suggestingFor: songs)
        await self.shuffle(self.loadedViewModel(first: songs))
        let saved = PersistedPlaybackSession(
            queue: self.player.playbackQueue, currentID: self.player.playbackQueue.current?.id, clock: (0, 200),
            currentVideoId: nil, ownerScope: PersistedPlaybackSession.authenticatedScope, shuffleMode: .smart
        )

        let data = try JSONEncoder().encode(saved)
        self.player.playbackQueue = try #require(try JSONDecoder().decode(PersistedPlaybackSession.self, from: data).restoredQueue())
        await self.player.queueLoader.fillSmartWindow()

        #expect(self.player.queue.count == 10)
        #expect(!self.hasSuggestions)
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
