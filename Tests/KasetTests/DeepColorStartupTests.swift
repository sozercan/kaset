import Foundation
import Observation
import Testing
@testable import Kaset

@Suite("Deep Color startup", .serialized, .tags(.service))
@MainActor
struct DeepColorStartupTests {
    private let harness = PlayerHarness()

    @Test("Restored artwork stays hidden until startup resolves the session owner", arguments: [false, true], [false, true])
    func waitsForOwnership(guestOwned: Bool, startsAsGuest: Bool) async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        player.session.save(ownerScope: guestOwned ? PersistedPlaybackSession.guestScope : PersistedPlaybackSession.authenticatedScope)

        let restored = PlayerService()
        restored.webPlayer = FakeMusicWebPlayer()
        restored.queuePersistenceDefaults = self.harness.defaults
        restored.smartShuffleConfig = player.smartShuffleConfig
        #expect(restored.session.restore())
        await confirmation("The theme updates when startup resolves the restored track") { changed in
            let artwork = withObservationTracking {
                restored.colorArtwork
            } onChange: {
                changed()
            }
            #expect(artwork.isEmpty)
            if startsAsGuest {
                restored.session.clearPlaybackForGuestStartup()
            } else {
                restored.session.clearGuestPlaybackForAuthenticatedStartup()
            }
        }
        #expect(restored.colorArtwork.isEmpty == (guestOwned != startsAsGuest))
    }
}
