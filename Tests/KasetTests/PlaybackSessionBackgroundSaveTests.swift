import Foundation
import Testing
@testable import Kaset

@Suite("Playback session background saves", .serialized, .tags(.service))
@MainActor
struct PlaybackSessionBackgroundSaveTests {
    private let harness = PlayerHarness()

    private func install(_ songs: [Song]) {
        let player = self.harness.player
        player.playbackQueue = PlaybackQueue(songs: songs)
        player.nowPlay(songs.first)
    }

    @Test("Rapid background saves write only the latest queue")
    func coalescesSaves() async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a", "b", "c"), startingAt: 0)
        await player.session.waitForPendingSave()
        let writes = player.session.writeCount
        for progress in 1 ... 5 {
            player.progress = Double(progress)
            player.session.saveSoon()
        }
        #expect(player.session.writeCount == writes)
        await player.session.waitForPendingSave()

        #expect(player.session.writeCount == writes + 1)
        let restored = self.harness.restored()
        #expect(restored.session.restore())
        #expect(restored.queue.map(\.videoId) == ["a", "b", "c"])
        #expect(restored.progress == 5)
    }

    @Test("An immediate save supersedes a pending background save")
    func immediateSaveWins() async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        player.progress = 5
        player.session.saveSoon()
        player.progress = 9
        player.session.save()
        await player.session.waitForPendingSave()

        let restored = self.harness.restored()
        #expect(restored.session.restore())
        #expect(restored.progress == 9)
    }

    @Test("Removing the last queued song deletes the saved session, and saving with nothing to save keeps it")
    func onlyEditingDeletes() async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        self.install(PlayerHarness.songs("a"))
        player.session.save()
        player.transport.stop()
        player.playbackQueue = PlaybackQueue()
        player.session.save()
        player.session.saveSoon()
        let kept = self.harness.restored()
        #expect(kept.session.restore())

        self.install(PlayerHarness.songs("a"))
        player.transport.stop()
        player.queueEditor.removeFromQueue(entryIDs: Set(player.queueEntries.map(\.id)))
        await player.session.waitForPendingSave()
        let deleted = self.harness.restored()
        #expect(!deleted.session.restore())
    }

    @Test("Sign-out discards a pending background save")
    func signOutDiscardsPendingSave() async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        player.session.saveSoon()
        player.session.clearPlaybackForSignOut()
        await player.session.waitForPendingSave()

        #expect(player.queue.isEmpty)
        let restored = self.harness.restored()
        #expect(!restored.session.restore())
    }

    @Test("Sign-out or an immediate save discards a background save that is already encoding", arguments: [false, true])
    func discardsInFlightSave(signsOut: Bool) async throws {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        await player.session.waitForPendingSave()
        let gate = AsyncGate()
        var encoded: PersistedPlaybackSession.Encoded?
        player.session.encodeInBackground = { session in
            encoded = session.encoded()
            await gate.wait()
            return encoded
        }
        self.install(PlayerHarness.songs("stale"))
        let writes = player.session.writeCount
        player.session.saveSoon()
        try #require(await eventually { encoded != nil })
        if signsOut {
            player.session.clearPlaybackForSignOut()
        } else {
            self.install(PlayerHarness.songs("b"))
            player.session.save()
        }
        await gate.open()
        await player.session.waitForPendingSave()

        #expect(player.session.writeCount == (signsOut ? writes : writes + 1))
        let restored = self.harness.restored()
        #expect(restored.session.restore() == !signsOut)
        #expect(restored.queue.map(\.videoId) == (signsOut ? [] : ["b"]))
    }

    @Test("Signing in clears a guest queue whose background save is still pending")
    func signInClearsPendingGuestSave() async {
        defer { self.harness.tearDown() }
        let auth = AuthService(webKitManager: MockWebKitManager())
        await auth.checkLoginStatus()
        let player = self.harness.player
        player.setAuthService(auth)
        await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        await player.session.waitForPendingSave()
        player.session.clearSaved()
        player.session.saveSoon()
        player.session.clearGuestPlaybackForAuthenticatedStartup()
        await player.session.waitForPendingSave()

        #expect(player.queue.isEmpty)
        let restored = self.harness.restored()
        #expect(!restored.session.restore())
    }

    @Test("Results requested before a privacy boundary cannot install a queue after it")
    func privacyBoundaryDiscardsPendingResults() async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        let intent = player.beginMusicPlaybackIntent()

        player.session.clearPlaybackForSignOut()

        #expect(player.queueLoader.installQueue(PlayerHarness.songs("b"), startingAt: 0, deferringSmartShuffleFill: false, intent: intent) == nil)
        #expect(player.queue.isEmpty)
    }
}
