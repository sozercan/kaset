import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct ScrobblingCoordinatorMixTests {
    @Test("Scrobbles and announces each mix entry with its own metadata")
    func chapterMix() async throws {
        let harness = try ScrobbleHarness(usesParser: true)
        harness.youTube.watchNextData = ScrobbleHarness.chapters(3, length: 600)
        harness.start(ScrobbleHarness.song("mix", duration: 1800))
        harness.play(seconds: 300)
        await harness.waitUntil { !harness.service.nowPlayingTracks.isEmpty }
        harness.seek(to: 600)
        harness.play(seconds: 250)
        await harness.waitUntil { harness.service.nowPlayingTracks.count == 2 }
        let tracks = harness.coordinator.queue.pendingTracks
        #expect(tracks.map(\.title) == ["Track 0", "Track 1"])
        #expect(tracks.map(\.artist) == ["DJ 0", "DJ 1"])
        #expect(tracks.map(\.duration) == [600, 600])
        #expect(harness.service.nowPlayingTracks.map(\.title) == ["Track 0", "Track 1"])
    }

    @Test("Waits for the grace period before fetching a tracklist for unknown durations")
    func unknownDurationGrace() async throws {
        let harness = try ScrobbleHarness(usesParser: true) { $0.unknownDurationParseDelay = .milliseconds(100) }
        harness.youTube.watchNextData = ScrobbleHarness.chapters(3, length: 600)
        harness.start(ScrobbleHarness.song("mix", duration: nil))
        harness.play(seconds: 250)
        #expect(harness.youTube.getWatchNextCallCount == 0)
        await harness.waitUntil { !harness.queuedTitles.isEmpty }
        #expect(harness.queuedTitles == ["Track 0"])
    }

    @Test("Short songs never fetch a tracklist")
    func shortSongSkipsFetch() async throws {
        let harness = try ScrobbleHarness(usesParser: true)
        harness.start(ScrobbleHarness.song("short", duration: 300))
        harness.play(seconds: 150)
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.queuedTitles == ["short"])
        #expect(harness.youTube.getWatchNextCallCount == 0)
    }

    @Test("Long videos without a tracklist, or whose fetch times out, scrobble as one track")
    func wholeTrackFallback() async throws {
        for timesOut in [false, true] {
            let gate = AsyncGate()
            let harness = try ScrobbleHarness(usesParser: true) { $0.mixParseTimeout = .milliseconds(50) }
            if timesOut {
                harness.youTube.watchNextData = ScrobbleHarness.chapters(3, length: 600)
                harness.youTube.beforeWatchNextReturn = { _ in await gate.wait() }
            }
            harness.start(ScrobbleHarness.song("long", duration: 1800))
            harness.play(seconds: 240)
            await harness.waitUntil { !harness.queuedTitles.isEmpty }
            #expect(harness.queuedTitles == ["long"])
            await gate.open()
        }
    }

    @Test("Finalizes a track that ends while its tracklist is still loading")
    func deferredFinalization() async throws {
        let gate = AsyncGate()
        let harness = try ScrobbleHarness(usesParser: true)
        harness.youTube.watchNextData = ScrobbleHarness.chapters(3, length: 600)
        harness.youTube.beforeWatchNextReturn = { _ in await gate.wait() }
        harness.start(ScrobbleHarness.song("mix", duration: 1800))
        harness.play(seconds: 300)
        harness.start(ScrobbleHarness.song("next", duration: 200))
        #expect(harness.queuedTitles.isEmpty)
        await gate.open()
        await harness.waitUntil { !harness.queuedTitles.isEmpty }
        #expect(harness.queuedTitles == ["Track 0"])
    }

    @Test("Termination enqueues a whole-track fallback when the tracklist never arrives")
    func terminationFallback() async throws {
        let gate = AsyncGate()
        let harness = try ScrobbleHarness(usesParser: true)
        harness.youTube.watchNextData = ScrobbleHarness.chapters(3, length: 600)
        harness.youTube.beforeWatchNextReturn = { _ in await gate.wait() }
        harness.start(ScrobbleHarness.song("mix", duration: 1800))
        harness.play(seconds: 300)
        await harness.coordinator.prepareForTermination(timeout: .milliseconds(50))
        #expect(harness.queuedTitles == ["mix"])
        await gate.open()
    }

    @Test(
        "Unproven tracklists announce the whole track and resolve when the track ends",
        arguments: [(playerDuration: 0.0, expected: ["Track 0", "Track 1"]), (playerDuration: 300.0, expected: ["mix"])]
    )
    func provisionalMix(playerDuration: TimeInterval, expected: [String]) async throws {
        let harness = try ScrobbleHarness(usesParser: true)
        harness.youTube.watchNextData = ScrobbleHarness.chapters(3, length: 100)
        harness.start(ScrobbleHarness.song("mix", duration: nil), playerDuration: playerDuration)
        await harness.waitUntil { harness.youTube.getWatchNextCompletionCount == 1 }
        harness.play(seconds: 160)
        await harness.waitUntil { !harness.service.nowPlayingTracks.isEmpty }
        #expect(harness.service.nowPlayingTracks.map(\.title) == ["mix"])
        #expect(harness.queuedTitles.isEmpty)
        harness.player.currentTrack = nil
        harness.coordinator.pollPlayerState()
        #expect(harness.queuedTitles == expected)
    }
}
