import Foundation
import Testing
@testable import Kaset

private let podcastEpisode = PodcastEpisode(
    id: "ep", title: "Episode", showTitle: "Show", showBrowseId: "MPSPPshow", description: nil, thumbnailURL: nil,
    publishedDate: nil, duration: nil, durationSeconds: 1800, playbackProgress: 0, isPlayed: false
).playbackSong
private let liveEpisode = ArtistEpisode(videoId: "live", title: "Live", isLive: true)

@Suite("Now playing", .serialized, .tags(.service))
@MainActor
struct NowPlayingTests {
    private let harness = PlayerHarness()

    private var player: PlayerService {
        self.harness.player
    }

    @Test("Next moves into the queue after a song or episode played outside it", arguments: [podcastEpisode, TestFixtures.makeSong(id: "x")])
    func nextLeavesStandaloneItem(item: Song) async {
        defer { self.harness.tearDown() }
        await self.player.playQueue(PlayerHarness.songs("a", "b", "c"), startingAt: 0)
        await self.player.play(song: item)
        #expect(self.player.activePlaybackQueueIndex == nil)
        #expect(self.player.canSkipForward)

        await self.player.next()

        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.player.activePlaybackQueueIndex == 1)
    }

    @Test("Next plays a song that was queued while something outside the queue was playing")
    func nextPlaysWaitingSong() async {
        defer { self.harness.tearDown() }
        await self.player.play(song: podcastEpisode)
        self.player.queueEditor.appendToQueue(PlayerHarness.songs("a", "b"))
        await self.player.next()
        #expect(self.player.currentTrack?.videoId == "a")

        await self.player.play(song: podcastEpisode)
        await self.player.next()
        #expect(self.player.currentTrack?.videoId == "b")
    }

    @Test("Play Next goes ahead of songs that are still waiting")
    func playNextBeforeWaitingSongs() async {
        defer { self.harness.tearDown() }
        await self.player.play(song: podcastEpisode)
        self.player.queueEditor.appendToQueue(PlayerHarness.songs("a", "b"))
        self.player.queueEditor.insertNextInQueue(PlayerHarness.songs("n"))
        #expect(self.player.queue.map(\.videoId) == ["n", "a", "b"])
        await self.player.next()
        #expect(self.player.currentTrack?.videoId == "n")
        await self.player.next()
        #expect(self.player.currentTrack?.videoId == "a")
    }

    @Test("Play Next stays behind a song that joined the queue while playing")
    func playNextAfterKeptSong() async {
        defer { self.harness.tearDown() }
        await self.player.play(song: TestFixtures.makeSong(id: "x"))
        self.player.clearQueue()
        self.player.queueEditor.insertNextInQueue(PlayerHarness.songs("n"))
        #expect(self.player.queue.map(\.videoId) == ["x", "n"])
        #expect(self.player.activePlaybackQueueIndex == 0)
    }

    @Test("Next after removing the playing entry plays the one that followed it", arguments: [("a", "b"), ("b", "c"), ("c", nil)])
    func nextAfterRemovingPlayingEntry(removed: String, expected: String?) async throws {
        defer { self.harness.tearDown() }
        let index = try #require(["a", "b", "c"].firstIndex(of: removed))
        await self.player.playQueue(PlayerHarness.songs("a", "b", "c"), startingAt: index)
        let playing = try #require(self.player.queueEntryIDOwningCurrentPlayback)
        self.player.queueEditor.removeFromQueue(entryIDs: [playing])

        await self.player.next()

        #expect(self.player.currentTrack?.videoId == expected ?? removed)
        #expect((self.player.state == .ended) == (expected == nil))
    }

    @Test("An episode with no queue has nowhere to skip to, and a live stream cannot restart")
    func skipAvailability() async {
        defer { self.harness.tearDown() }
        #expect(self.player.canSkipForward)
        await self.player.play(song: podcastEpisode)
        #expect(!self.player.canSkipForward)
        #expect(self.player.canSkipBackward)
        await self.player.playEpisode(liveEpisode)
        #expect(!self.player.canSkipForward)
        #expect(!self.player.canSkipBackward)
    }

    @Test("Metadata found for the playing queue entry reaches the player")
    func enrichmentReachesPlayer() async {
        defer { self.harness.tearDown() }
        self.harness.client.playback.getSongErrorsByCallCount[1] = URLError(.timedOut)
        self.player.enricher.initialDelay = .milliseconds(20)
        self.harness.client.playback.songResponses["a"] = TestFixtures.makeSong(id: "a", title: "Resolved")
        await self.player.playQueue([.unresolved(videoId: "a")], startingAt: 0)
        #expect(self.player.currentTrack?.title == nil)
        #expect(await eventually { self.player.currentTrack?.title == "Resolved" })
    }

    @Test("Removing the playing entry keeps it playing, and undo puts it back without a reload")
    func removedEntryKeepsPlaying() async throws {
        defer { self.harness.tearDown() }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        self.harness.confirm(progress: 12)
        let owner = try #require(self.player.queueEntryIDOwningCurrentPlayback)

        self.player.queueEditor.removeFromQueue(entryIDs: [owner])
        #expect(self.player.currentTrack?.videoId == "a")
        #expect(self.player.queueEntryIDOwningCurrentPlayback == nil)

        await self.player.queueEditor.undoQueue(intent: self.player.beginMusicPlaybackIntent())
        #expect(self.player.queueEntryIDOwningCurrentPlayback == owner)
        #expect(self.harness.web.loads.count == 1)
    }

    @Test("Clearing the queue keeps a song played outside it")
    func clearKeepsStandaloneSong() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        await self.player.play(song: TestFixtures.makeSong(id: "x"))
        self.player.clearQueue()
        #expect(self.player.queue.map(\.videoId) == ["x"])
        #expect(self.player.activePlaybackQueueIndex == 0)
    }

    @Test("Episodes play through WebKit wherever they were started", arguments: [podcastEpisode, liveEpisode.playbackSong])
    func episodesUseWebKit(item: Song) async {
        defer { self.harness.tearDown() }
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in throw URLError(.cancelled) }
        await self.player.play(song: item)
        #expect(self.player.nativeAudio == nil)
        #expect(self.harness.load?.route == .web(item.isLive ? .live : .podcast))
        #expect(self.harness.web.loads.map(\.videoId) == [item.videoId])
    }

    @Test("A song after an episode is not queued up inside the web page when native audio is on")
    func episodeDoesNotInjectNativeSong() async {
        defer { self.harness.tearDown() }
        self.player.transport.nativeQuality = { .auto }
        await self.player.playQueue([podcastEpisode] + PlayerHarness.songs("a"), startingAt: 0)
        self.harness.confirm("ep")
        #expect(self.player.webSync.expectedNextEntry() == nil)
        self.player.transport.nativeQuality = { nil }
        #expect(self.player.webSync.expectedNextEntry()?.song.videoId == "a")
    }

    @Test("A saved session remembers episodes and live streams", arguments: [podcastEpisode, liveEpisode.playbackSong])
    func restoredKind(item: Song) async {
        defer { self.harness.tearDown() }
        await self.player.play(song: item)
        self.player.progress = 40
        self.player.session.save()

        let restored = self.harness.restored()
        restored.session.restore()
        #expect(restored.currentTrack?.isEpisode == true)
        #expect(restored.isCurrentItemLive == item.isLive)
        #expect(restored.progress == (item.isLive ? 0 : 40))
    }

    @Test("Each start is a new play, and a reload is not")
    func playIdentity() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue(PlayerHarness.songs("a", "a"), startingAt: 0)
        self.harness.confirm()
        let first = self.player.playID
        self.player.transport.reload(at: 5, playing: true)
        #expect(self.player.playID == first)
        self.harness.confirm()
        await self.player.next()
        let second = self.player.playID
        #expect(second != first)
        self.player.repeatMode = .one
        await self.player.transport.trackEnded()
        #expect(self.player.playID != second)
    }

    @Test("Only albums with a page are linked")
    func linkedAlbum() {
        var song = TestFixtures.makeSong()
        for (id, isLinked) in [(AlbumID("MPREb_1"), true), ("OLAK5uy_1", true), ("inline:album:Unknown", false)] {
            song.album = TestFixtures.makeAlbum(id: id)
            #expect((NowPlayingLinks(track: song).album != nil) == isLinked)
        }
    }

    @Test("A podcast credit is not looked up as an artist")
    func episodeCreditIsNotSearched() async {
        var episode = podcastEpisode
        episode.artists = [.text("Show")]
        #expect(await NowPlayingLinks.resolveArtist(for: episode, client: self.harness.client) == nil)
        #expect(await NowPlayingLinks.resolveAlbum(for: episode, client: self.harness.client) == nil)
        #expect(!NowPlayingLinks.canSearch(for: episode))
        #expect(NowPlayingLinks.canSearch(for: TestFixtures.makeSong()))
        #expect(!self.harness.client.searchCalled)
    }

    @Test("Starting an ID as an episode replaces the song it was taken for, and not the other way around")
    func episodeReplacesUnresolvedItem() async {
        defer { self.harness.tearDown() }
        await self.player.play(videoId: "ep")
        self.harness.confirm("ep")
        await self.player.play(song: podcastEpisode)
        #expect(self.player.currentTrack?.isEpisode == true)
        #expect(self.harness.web.loads.count == 2)
        self.harness.confirm("ep")
        await self.player.play(videoId: "ep")
        #expect(self.player.currentTrack?.isEpisode == true)
        #expect(self.harness.web.loads.count == 2)
    }

    @Test("An item found to be an episode while native audio plays it moves to WebKit")
    func resolvedEpisodeLeavesNativeAudio() async {
        defer {
            self.player.transport.stop()
            self.harness.tearDown()
        }
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in
            try await Task.sleep(for: .seconds(10))
            throw URLError(.cancelled)
        }
        self.harness.client.playback.songResponses["ep"] = podcastEpisode
        await self.player.play(videoId: "ep")
        #expect(self.player.nativeAudio != nil)
        #expect(await eventually { self.harness.load?.route == .web(.podcast) })
        #expect(self.player.nativeAudio == nil)
    }

    @Test("Ending a restored item that was never loaded replays it from the start")
    func replayAfterDeferredEnd() async {
        defer { self.harness.tearDown() }
        await self.player.play(song: TestFixtures.makeSong(id: "a", duration: 200))
        self.player.progress = 40
        self.player.session.save()
        let restored = self.harness.restored()
        restored.session.restore()
        await restored.seek(to: 200)
        #expect(restored.state == .ended)
        await restored.resume()
        #expect(restored.binding.load?.startAt == 0)
    }

    @Test("Repeat All with one entry starts a new play from the beginning")
    func repeatAllSingleEntry() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        self.harness.confirm(progress: 199)
        self.player.repeatMode = .all
        let first = self.player.playID
        await self.player.transport.trackEnded()
        #expect(self.player.playID != first)
        #expect(self.player.progress == 0)
        #expect(self.harness.web.calls.suffix(2) == [.seek(0), .play])
        #expect(self.harness.web.loads.count == 1)
    }

    @Test("A queued live stream has no position to return to")
    func liveStreamPosition() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue([liveEpisode.playbackSong] + PlayerHarness.songs("a"), startingAt: 0)
        self.harness.confirm("live", progress: 500, duration: 900)
        #expect(self.player.resumePosition == 0)
        await self.player.previous()
        #expect(!self.harness.web.calls.contains(.seek(0)))
        self.player.queueEditor.recordUndo()
        await self.player.playQueue(PlayerHarness.songs("b"), startingAt: 0)
        await self.player.queueEditor.undoQueue(intent: self.player.beginMusicPlaybackIntent())
        #expect(self.harness.load?.videoId == "live")
        #expect(self.harness.load?.startAt == 0)
    }
}
