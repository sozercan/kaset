import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
@MainActor
struct PlayerControlTests {
    @Test("Shuffle and repeat report each mode, and smart shuffle gets a badge")
    func modeValues() {
        let player = PlayerService()
        let shuffle = [PlayerService.ShuffleMode.off, .on, .smart].map { mode -> String? in
            player.shuffleMode = mode
            return PlayerControl.shuffle(player).value
        }
        #expect(shuffle == [String(localized: "Off"), String(localized: "On"), String(localized: "Smart")])
        #expect(PlayerControl.shuffle(player).badge == "sparkles")
        let repeats = [PlayerService.RepeatMode.off, .all, .one].map { mode -> PlayerControl in
            player.repeatMode = mode
            return PlayerControl.repeatMode(player)
        }
        #expect(repeats.map(\.value) == [String(localized: "Off"), String(localized: "All"), String(localized: "One")])
        #expect(repeats.map(\.isActive) == [false, true, true])
        #expect(repeats[2].symbol == "repeat.1")
    }

    @Test("Like reflects the current rating and track-bound controls need a track")
    func likeAndAvailability() {
        let player = PlayerService()
        #expect(PlayerControl.like(player).value == String(localized: "Not liked"))
        #expect(!PlayerControl.shuffle(player).isEnabled)
        #expect(!PlayerControl.repeatMode(player).isEnabled)
        #expect(!PlayerControl.video(player).isEnabled)
        player.setSongLikeStatusManager(SongLikeStatusManager())
        player.currentTrack = TestFixtures.makeSong(id: "v1")
        player.songLikeStatusManager.setStatus(.like, for: "v1")
        #expect(PlayerControl.like(player).value == String(localized: "Liked"))
        #expect(PlayerControl.like(player).symbol == "hand.thumbsup.fill")
        player.songLikeStatusManager.setStatus(.dislike, for: "v1")
        #expect(PlayerControl.dislike(player).value == String(localized: "Disliked"))
    }
}
