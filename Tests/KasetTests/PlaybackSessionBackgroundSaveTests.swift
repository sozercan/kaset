import Foundation
import Testing
@testable import Kaset

@Suite("Playback session background saves", .serialized, .tags(.service))
@MainActor
struct PlaybackSessionBackgroundSaveTests {
    private let harness = PlayerHarness()

    private func restored() -> PlayerService {
        let player = PlayerService()
        player.webPlayer = FakeMusicWebPlayer()
        player.queuePersistenceDefaults = self.harness.defaults
        return player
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
        let restored = self.restored()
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

        let restored = self.restored()
        #expect(restored.session.restore())
        #expect(restored.progress == 9)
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
        let restored = self.restored()
        #expect(!restored.session.restore())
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
        let restored = self.restored()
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
