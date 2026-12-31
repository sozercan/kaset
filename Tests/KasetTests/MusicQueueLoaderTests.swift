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
}
