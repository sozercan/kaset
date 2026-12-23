import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct ScrobblingCoordinatorTests {
    @Test(
        "Scrobbles once play time meets the threshold",
        arguments: [
            (duration: 200.0, played: 99, scrobbles: 0),
            (duration: 200.0, played: 100, scrobbles: 1),
            (duration: 600.0, played: 239, scrobbles: 0),
            (duration: 600.0, played: 240, scrobbles: 1),
            (duration: 29.0, played: 29, scrobbles: 0),
        ]
    )
    func threshold(duration: TimeInterval, played: Int, scrobbles: Int) throws {
        let harness = try ScrobbleHarness()
        harness.start(ScrobbleHarness.song("song", duration: duration))
        let startedAt = harness.clock.now
        harness.play(seconds: played)
        #expect(harness.queuedTitles.count == scrobbles)
        #expect(harness.coordinator.queue.pendingTracks.allSatisfy { $0.timestamp == startedAt })
    }

    @Test("Paused time and seeks do not count toward the threshold")
    func pausedAndSeekedTimeIgnored() throws {
        let harness = try ScrobbleHarness()
        harness.start(ScrobbleHarness.song("song", duration: 200))
        harness.play(seconds: 60, isPlaying: false)
        harness.seek(to: 150)
        harness.play(seconds: 40)
        harness.player.nowPlay(nil)
        harness.coordinator.pollPlayerState()
        #expect(harness.queuedTitles.isEmpty)
    }

    @Test("Replaying after a scrobble scrobbles again")
    func replay() throws {
        let harness = try ScrobbleHarness()
        harness.start(ScrobbleHarness.song("song", duration: 200))
        harness.play(seconds: 120)
        harness.seek(to: 0)
        harness.play(seconds: 100)
        #expect(harness.queuedTitles == ["song", "song"])
        #expect(Set(harness.coordinator.queue.pendingTracks.map(\.timestamp)).count == 2)
    }

    @Test("Announces now playing once per play while playing")
    func nowPlaying() async throws {
        let harness = try ScrobbleHarness()
        harness.start(ScrobbleHarness.song("song", duration: 200))
        harness.play(seconds: 120)
        await harness.waitUntil { !harness.service.nowPlayingTracks.isEmpty }
        harness.seek(to: 0)
        await harness.waitUntil { harness.service.nowPlayingTracks.count == 2 }
        harness.play(seconds: 3, isPlaying: false)
        harness.player.nowPlay(ScrobbleHarness.song("next", duration: 200))
        harness.play(seconds: 3, isPlaying: false)
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.service.nowPlayingTracks.map(\.title) == ["song", "song"])
    }

    @Test("Ignores services that are disabled or disconnected")
    func ineligibleServices() async throws {
        for disable in [true, false] {
            let harness = try ScrobbleHarness()
            if disable {
                harness.settings.setServiceEnabled("Mock", false)
            } else {
                harness.service.authState = .disconnected
            }
            harness.start(ScrobbleHarness.song("song", duration: 200))
            harness.play(seconds: 120)
            try await Task.sleep(for: .milliseconds(20))
            #expect(harness.queuedTitles.isEmpty)
            #expect(harness.service.nowPlayingTracks.isEmpty)
        }
    }

    @Test("Two plays of one song are not added together")
    func consecutivePlaysOfOneSong() throws {
        let harness = try ScrobbleHarness()
        for _ in 0 ..< 2 {
            harness.start(ScrobbleHarness.song("song", duration: 300))
            harness.play(seconds: 80)
        }
        #expect(harness.queuedTitles.isEmpty)
        harness.play(seconds: 70)
        #expect(harness.queuedTitles == ["song"])
    }

    @Test("A corrected title does not split a play")
    func metadataChange() throws {
        let harness = try ScrobbleHarness()
        harness.start(ScrobbleHarness.song("video", title: "First", duration: 200))
        harness.play(seconds: 60)
        harness.player.updateCurrentTrack { _ in ScrobbleHarness.song("video", title: "Second", duration: 200) }
        harness.play(seconds: 60)
        #expect(harness.queuedTitles == ["Second"])
    }

    @Test("Podcast episodes are not scrobbled or announced as songs")
    func episodesAreNotSongs() async throws {
        let harness = try ScrobbleHarness()
        var episode = ScrobbleHarness.song("episode", duration: 200)
        episode.musicVideoType = .podcastEpisode
        harness.start(episode)
        harness.play(seconds: 150)
        try await Task.sleep(for: .milliseconds(20))
        #expect(harness.queuedTitles.isEmpty)
        #expect(harness.service.nowPlayingTracks.isEmpty)
    }

    @Test("A play waits for its title and artist and keeps the time already played")
    func metadataArrives() throws {
        let harness = try ScrobbleHarness()
        harness.start(.unresolved(videoId: "video"), playerDuration: 200)
        harness.play(seconds: 120)
        #expect(harness.queuedTitles.isEmpty)
        harness.player.updateCurrentTrack { _ in ScrobbleHarness.song("video", title: "Resolved", duration: 200) }
        harness.play(seconds: 1)
        #expect(harness.queuedTitles == ["Resolved"])
    }

    @Test("Flushes queued scrobbles to eligible services after the flush delay")
    func flush() async throws {
        let harness = try ScrobbleHarness { $0.flushDelay = .milliseconds(10) }
        harness.start(ScrobbleHarness.song("song", duration: 200))
        harness.play(seconds: 100)
        #expect(harness.queuedTitles == ["song"])
        await harness.waitUntil { harness.coordinator.queue.isEmpty }
        #expect(harness.service.scrobbledBatches.map { $0.map(\.title) } == [["song"]])
    }

    @Test("Restores each service's session")
    func restoreAuthState() throws {
        let harness = try ScrobbleHarness()
        harness.coordinator.restoreAuthState()
        #expect(harness.service.restoreSessionCalled)
    }
}
