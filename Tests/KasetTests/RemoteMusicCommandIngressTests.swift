import Foundation
import Testing
@testable import Kaset

@Suite("Remote music commands", .serialized, .tags(.service))
@MainActor
struct RemoteMusicCommandIngressTests {
    private static let songs = ["current", "next", "last"].map { TestFixtures.makeSong(id: $0, duration: 180) }

    private static func now() -> Double {
        Date().timeIntervalSince1970 * 1000
    }

    @Test("A command captured before a newer native intent is stale when delivered")
    func capturedCommandCannotSupersedeNewerIntent() async {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        await harness.player.playQueue(Self.songs, startingAt: 0)
        let capturedAt = Self.now() - 1000

        await NowPlayingManager.handleMusic(.nextPrevious(direction: .forward), issuedAt: capturedAt, player: harness.player, usesSkipStyle: false)

        #expect(harness.player.currentTrack?.videoId == "current")
    }

    @Test("Commands captured together all apply in capture order")
    func queuedCommandsApplyInOrder() async {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        await harness.player.playQueue(Self.songs, startingAt: 0)
        let capturedAt = Self.now() + 1

        for offset in [0.0, 1] {
            await NowPlayingManager.handleMusic(
                .nextPrevious(direction: .forward), issuedAt: capturedAt + offset, player: harness.player, usesSkipStyle: false
            )
        }

        #expect(harness.player.currentTrack?.videoId == "last")
    }

    @Test("Skip-style controls seek instead of changing tracks, except during ads")
    func skipStyleSeeks() async {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        await harness.player.playQueue(Self.songs, startingAt: 0)
        harness.confirm(progress: 30, duration: 180)

        await NowPlayingManager.handleMusic(.nextPrevious(direction: .forward), issuedAt: Self.now() + 1, player: harness.player, usesSkipStyle: true)
        #expect(harness.player.currentTrack?.videoId == "current")
        #expect(harness.player.progress == 45)

        harness.player.isShowingAd = true
        await NowPlayingManager.handleMusic(.absoluteSeek(position: 90), issuedAt: Self.now() + 2, player: harness.player, usesSkipStyle: true)
        #expect(harness.player.progress == 45)
    }
}
