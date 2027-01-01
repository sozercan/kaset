import Foundation
import Testing
@testable import Kaset

@Suite("Music queue loading", .serialized, .tags(.service))
@MainActor
struct MusicQueueLoaderTests {
    private let harness = PlayerHarness()

    private var player: PlayerService {
        self.harness.player
    }

    @Test("A radio starts on its seed and fills in related songs without repeats")
    func radio() async {
        defer { self.harness.tearDown() }
        self.harness.client.radioQueueSongs["seed"] = PlayerHarness.songs("seed", "r1", "r1", "r2")
        await self.player.playWithRadio(song: TestFixtures.makeSong(id: "seed"))
        #expect(self.harness.load?.videoId == "seed")
        #expect(self.player.queue.map(\.videoId) == ["seed", "r1", "r2"])
    }

    @Test("Starting radio from the playing entry keeps history and replaces what follows")
    func startRadioFromCurrent() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue(PlayerHarness.songs("a", "b", "c"), startingAt: 1)
        self.harness.confirm()
        self.harness.client.radioQueueSongs["b"] = PlayerHarness.songs("a", "r1")
        let token = self.harness.load?.token

        await self.player.startRadio(song: TestFixtures.makeSong(id: "b"), intent: self.player.beginMusicPlaybackIntent())

        #expect(self.player.queue.map(\.videoId) == ["a", "b", "r1"])
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.harness.load?.token == token)
    }

    @Test("Starting radio syncs the new successor, and on an ended shuffled track plays the entry after the seed")
    func startRadioSyncsAndPlaysNext() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue(PlayerHarness.songs("a", "b", "c"), startingAt: 1)
        self.harness.confirm()
        self.harness.client.radioQueueSongs["b"] = PlayerHarness.songs("r1", "r2", "r3", "r4")
        self.harness.web.reset()

        await self.player.startRadio(song: TestFixtures.makeSong(id: "b"), intent: self.player.beginMusicPlaybackIntent())
        #expect(self.harness.web.calls.contains(.inject(videoId: "r1", after: "b")))

        self.player.queueEditor.setShuffleMode(.on)
        self.player.transport.markEnded()
        await self.player.startRadio(song: TestFixtures.makeSong(id: "b"), intent: self.player.beginMusicPlaybackIntent())
        let ownerIndex = self.player.queue.firstIndex { $0.videoId == "b" } ?? -1
        #expect(self.player.currentTrack?.videoId != "b")
        #expect(self.player.currentIndex == ownerIndex + 1)
    }

    @Test("A mix pages in more songs as the queue runs low")
    func mixContinuation() async {
        defer { self.harness.tearDown() }
        self.harness.client.mixQueueResult = RadioQueueResult(songs: PlayerHarness.songs("m1", "m2"), continuationToken: "next")
        self.harness.client.mixQueueContinuationResult = RadioQueueResult(songs: PlayerHarness.songs("m2", "m3", "m3"), continuationToken: nil)

        await self.player.playWithMix(playlistId: "RDmix", startVideoId: nil)
        #expect(self.player.queue.count == 2)
        await self.player.next()

        #expect(await eventually { self.player.queue.map(\.videoId).contains("m3") })
        #expect(self.player.queue.count == 3)
        #expect(self.harness.client.getMixQueueContinuationCallCount == 1)
    }

    @Test("Smart shuffle inserts suggestions after every Nth original and strips them when turned off")
    func smartShuffle() async {
        defer { self.harness.tearDown() }
        self.player.smartShuffleConfig = { SmartShuffle.Config(isEnabled: true, suggestEveryN: 2, burst: 1, suggestionsAhead: 1) }
        await self.player.playQueue(PlayerHarness.songs("a", "b", "c", "d"), startingAt: 0)
        for id in ["a", "b", "c", "d"] {
            self.harness.client.radioQueueSongs[id] = PlayerHarness.songs("a", "s-\(id)")
        }

        self.player.queueEditor.setShuffleMode(.smart)
        #expect(await eventually { self.player.queueEntries.contains { $0.source == .suggested } })
        let seed = self.player.queueEntries[1].song.videoId
        #expect(self.player.queueEntries[2].song.videoId == "s-\(seed)")
        #expect(self.player.queueEntries.count { $0.source == .suggested } == 1)

        self.player.queueEditor.setShuffleMode(.off)
        #expect(!self.player.queueEntries.contains { $0.source == .suggested })
    }

    @Test("A deferred load hands back a token that later pages can append through")
    func deferredLoadAppends() async throws {
        defer { self.harness.tearDown() }
        let token = try #require(await self.player.playQueue(
            PlayerHarness.songs("a"), startingAt: 0, deferringSmartShuffleFill: true, intent: self.player.beginMusicPlaybackIntent()
        ))
        #expect(self.player.queueLoader.isCurrentQueueLoad(token))
        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("b"))
        await self.player.queueLoader.endQueueLoading(token)
        #expect(self.player.queue.map(\.videoId) == ["a", "b"])

        await self.player.playQueue(PlayerHarness.songs("x"), startingAt: 0)
        #expect(!self.player.queueLoader.isCurrentQueueLoad(token))
    }

    private func endWhileLoading(_ songs: [Song] = PlayerHarness.songs("a", "b")) async throws -> UUID {
        let token = try #require(await self.player.playQueue(
            songs, startingAt: songs.count - 1, deferringSmartShuffleFill: true, intent: self.player.beginMusicPlaybackIntent()
        ))
        self.harness.confirm()
        self.harness.end()
        try #require(await eventually { self.player.state == .ended })
        return token
    }

    @Test("A queue that runs out while more songs load continues with the first one to arrive")
    func continuesWhenSongsArrive() async throws {
        defer { self.harness.tearDown() }
        let token = try await self.endWhileLoading()

        #expect(self.player.queueLoader.waitingForSongs)
        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("c", "d"))
        #expect(!self.player.queueLoader.waitingForSongs)
        #expect(self.player.currentTrack?.videoId == "c")
        #expect(self.harness.load?.videoId == "c")
        #expect(self.player.binding.wantsPlayback)

        await self.player.queueLoader.endQueueLoading(token)
        #expect(self.player.currentTrack?.videoId == "c")
        await self.player.previous()
        #expect(self.player.currentTrack?.videoId == "b")
    }

    enum RepeatedEnd: CaseIterable {
        case autoplay, trackEnded
    }

    @Test("A repeated end signal does not stop the queue from continuing", arguments: RepeatedEnd.allCases)
    func repeatedEndKeepsContinuing(_ signal: RepeatedEnd) async throws {
        defer { self.harness.tearDown() }
        _ = try await self.endWhileLoading()
        self.harness.web.reset()
        switch signal {
        case .autoplay: self.harness.confirm("autoplay")
        case .trackEnded: self.harness.end()
        }
        try #require(await eventually { self.harness.web.calls.contains(.pause) })
        #expect(self.player.state == .ended)

        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("c"))
        #expect(self.harness.load?.videoId == "c")
        #expect(self.player.binding.wantsPlayback)
    }

    @Test("Seeking a replayed song to its end while paused does not start songs that arrive later")
    func seekingBackThenToEndStaysStopped() async throws {
        defer { self.harness.tearDown() }
        _ = try await self.endWhileLoading()
        await self.player.transport.seek(to: 10)
        #expect(self.player.state != .ended)
        await self.player.transport.seek(to: 200)
        #expect(self.player.state == .ended)

        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("c"))
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(!self.player.binding.wantsPlayback)
    }

    @Test("Next on the last loaded song continues once more songs arrive")
    func nextContinuesWhenSongsArrive() async throws {
        defer { self.harness.tearDown() }
        _ = try #require(await self.player.playQueue(
            PlayerHarness.songs("a"), startingAt: 0, deferringSmartShuffleFill: true, intent: self.player.beginMusicPlaybackIntent()
        ))
        self.harness.confirm()
        await self.player.next()
        #expect(self.player.state == .ended)

        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("b"))
        #expect(self.harness.load?.videoId == "b")
        #expect(self.player.binding.wantsPlayback)
    }

    @Test("Seeking before the first load is confirmed cancels a pending Next", arguments: [false, true])
    func seekBeforeConfirmation(toEnd: Bool) async throws {
        defer { self.harness.tearDown() }
        _ = try #require(await self.player.playQueue(
            PlayerHarness.songs("a"), startingAt: 0, deferringSmartShuffleFill: true, intent: self.player.beginMusicPlaybackIntent()
        ))
        await self.player.next()
        try #require(self.player.state == .ended)
        try #require(self.player.duration > 10)
        let position = toEnd ? self.player.duration : 10
        await self.player.transport.seek(to: position)
        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("b"))
        #expect(self.player.currentTrack?.videoId == "a")
        #expect(self.player.progress == position)
        #expect(!self.player.binding.wantsPlayback)
    }
}

extension MusicQueueLoaderTests {
    @Test("Retry resumes at the failed cursor without replaying earlier pages or overriding a pause", arguments: [false, true])
    func retryFailedPage(paused: Bool) async throws {
        defer { self.harness.tearDown() }
        let harness = self.harness
        let playlist = TestFixtures.makePlaylist(id: "VLPL-retry")
        let client = harness.client
        client.playlistDetails[playlist.id] = PlaylistDetail(playlist: playlist, tracks: PlayerHarness.songs("a"))
        client.playlistContinuationTracks[playlist.id] = [PlayerHarness.songs("b"), PlayerHarness.songs("c")]
        client.beforePlaylistContinuationReturn = { @MainActor _ in
            guard client.getPlaylistContinuationCallCount == 2 else { return }
            await harness.player.next()
            harness.confirm()
            harness.end()
            #expect(await eventually { harness.player.state == .ended })
            client.shouldThrowError = URLError(.notConnectedToInternet)
        }
        await PlaylistPlaybackActions.playPlaylist(playlist, client: client, playerService: self.player).value
        client.beforePlaylistContinuationReturn = nil
        client.shouldThrowError = nil
        try #require(self.player.queueLoader.canRetry)
        if paused { self.player.transport.pause() }
        await self.player.queueLoader.retryLoading()
        #expect(!self.player.queueLoader.canRetry)
        #expect(self.player.queue.map(\.videoId) == ["a", "b", "c"])
        #expect(self.player.currentTrack?.videoId == (paused ? "b" : "c"))
        #expect(self.player.binding.wantsPlayback == !paused)
        #expect(client.getPlaylistContinuationCallCount == 3)
    }

    @Test("A replacement queue discards its predecessor's retry")
    func replacementDropsRetry() async throws {
        defer { self.harness.tearDown() }
        let token = try await self.endWhileLoading()
        self.player.queueLoader.failedToLoadPage(token) { _ in Issue.record("Retried an obsolete playlist") }
        try #require(self.player.queueLoader.canRetry)
        await self.player.playQueue(PlayerHarness.songs("replacement"), startingAt: 0)
        #expect(!self.player.queueLoader.canRetry)
        await self.player.queueLoader.retryLoading()
        #expect(self.player.currentTrack?.videoId == "replacement")
    }

    @Test("Turning off shuffle restores the playlist order of retried pages", arguments: [1, 3])
    func originalOrderAfterRetry(initialCount: Int) async throws {
        defer { self.harness.tearDown() }
        let playlist = TestFixtures.makePlaylist(id: "VLPL-shuffle-retry")
        let songs = (0 ..< 40).map { TestFixtures.makeSong(id: "song-\($0)") }
        let client = self.harness.client
        client.playlistDetails[playlist.id] = PlaylistDetail(playlist: playlist, tracks: Array(songs.prefix(initialCount)))
        let firstPage = Array(songs[initialCount ..< 23])
        client.playlistContinuationTracks[playlist.id] = [firstPage, Array(songs.dropFirst(23))]
        client.beforePlaylistContinuationReturn = { @MainActor _ in
            if client.getPlaylistContinuationCallCount == 2 { client.shouldThrowError = URLError(.notConnectedToInternet) }
        }
        self.player.shuffleMode = .on
        await PlaylistPlaybackActions.playPlaylist(playlist, client: client, playerService: self.player).value
        client.beforePlaylistContinuationReturn = nil
        client.shouldThrowError = nil
        try #require(self.player.queueLoader.canRetry)
        let partial = self.player.queue.map(\.videoId)
        #expect(Array(partial.dropFirst(initialCount)) != firstPage.map(\.videoId))
        await self.player.queueLoader.retryLoading()
        #expect(Array(self.player.queue.prefix(partial.count)).map(\.videoId) == partial)
        self.player.playbackQueue.unshuffle()
        #expect(self.player.queue.map(\.videoId) == songs.map(\.videoId))
    }

    @Test("A playlist whose first page ends early continues into the next page")
    func playlistContinuesIntoNextPage() async {
        defer { self.harness.tearDown() }
        let harness = self.harness
        let playlist = TestFixtures.makePlaylist(id: "VLPL-continue")
        harness.client.playlistDetails[playlist.id] = PlaylistDetail(playlist: playlist, tracks: PlayerHarness.songs("a"), duration: nil)
        harness.client.playlistContinuationTracks[playlist.id] = [PlayerHarness.songs("b", "c")]
        harness.client.beforePlaylistContinuationReturn = { @MainActor _ in
            harness.confirm()
            harness.end()
            #expect(await eventually { harness.player.state == .ended })
        }

        await PlaylistPlaybackActions.playPlaylist(playlist, client: harness.client, playerService: harness.player).value

        #expect(self.player.queue.map(\.videoId) == ["a", "b", "c"])
        #expect(self.harness.load?.videoId == "b")
        #expect(self.player.binding.wantsPlayback)
    }

    @Test("Native playback that runs out while songs load continues with the next one")
    func nativePlaybackContinues() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 1)
        defer { self.harness.tearDown(removing: url) }
        self.player.localVolume = 0
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        _ = try #require(await self.player.playQueue(
            PlayerHarness.songs("a"), startingAt: 0, deferringSmartShuffleFill: true, intent: self.player.beginMusicPlaybackIntent()
        ))
        try #require(self.player.nativeAudio != nil)
        try #require(await eventually(timeout: .seconds(5)) { self.player.state == .ended })

        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("b"))
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(await eventually(timeout: .seconds(5)) { self.player.isPlaying && self.player.progress > 0 })
        #expect(self.harness.web.loads.isEmpty)
    }

    enum Interruption: CaseIterable {
        case pause, replay, replayThenPause, seekBack, stop, sleep
    }

    @Test("Songs that arrive after the user takes over an ended queue do not start playing", arguments: Interruption.allCases)
    func respectsInterruption(_ interruption: Interruption) async throws {
        defer { self.harness.tearDown() }
        _ = try await self.endWhileLoading()
        switch interruption {
        case .pause: self.player.transport.pause()
        case .replay: self.player.transport.resume()
        case .replayThenPause:
            self.player.transport.resume()
            self.player.transport.pause()
        case .seekBack: await self.player.transport.seek(to: 10)
        case .stop: self.player.transport.stop()
        case .sleep: self.player.beginMusicPlaybackIntent()
        }
        let track = self.player.currentTrack?.videoId
        let isPlaying = self.player.binding.wantsPlayback
        #expect(!self.player.queueLoader.waitingForSongs)

        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("c"))

        #expect(self.player.currentTrack?.videoId == track)
        #expect(self.player.binding.wantsPlayback == isPlaying)
        #expect(self.harness.web.loads.allSatisfy { $0.videoId == "b" })
    }

    @Test("Reaching the end while paused does not start songs that arrive later")
    func staysStoppedWhenPausedAtEnd() async throws {
        defer { self.harness.tearDown() }
        _ = try #require(await self.player.playQueue(
            PlayerHarness.songs("a"), startingAt: 0, deferringSmartShuffleFill: true, intent: self.player.beginMusicPlaybackIntent()
        ))
        self.harness.confirm()
        self.player.transport.pause()
        await self.player.transport.seek(to: 200)
        #expect(self.player.state == .ended)

        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("b"))
        #expect(self.player.currentTrack?.videoId == "a")
        #expect(!self.player.binding.wantsPlayback)
    }

    @Test("A queue that finishes loading without more songs stays ended")
    func staysEndedWithoutMoreSongs() async throws {
        defer { self.harness.tearDown() }
        let token = try await self.endWhileLoading()
        self.player.queueLoader.appendOriginalTracks([])
        await self.player.queueLoader.endQueueLoading(token)
        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("c"))
        #expect(self.player.state == .ended)
        #expect(self.player.currentTrack?.videoId == "b")
    }
}
