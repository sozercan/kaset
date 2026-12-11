import MediaPlayer
import Testing
@testable import Kaset

@Suite("Now playing claim", .serialized, .tags(.service))
@MainActor
struct NowPlayingClaimTests {
    private static let pausedVideo = NowPlayingManager.ActiveVideoClaim(title: "Video", artist: "Channel", playbackState: .paused)
    private static let pausedClaim = NowPlayingManager.NowPlayingClaim.claim(title: "Video", artist: "Channel", playbackState: .paused)

    @Test("Music playback state maps to the expected claim")
    func desiredClaimForMusic() {
        #expect(NowPlayingManager.desiredClaim(state: .playing, hasTrack: true, activeVideo: nil) == .stateOnly(.playing))
        for state in [PlayerService.PlaybackState.loading, .buffering] {
            #expect(NowPlayingManager.desiredClaim(state: state, hasTrack: true, activeVideo: nil) == .handsOff)
        }
        for state in [PlayerService.PlaybackState.paused, .ended, .idle, .error("boom")] {
            #expect(NowPlayingManager.desiredClaim(state: state, hasTrack: true, activeVideo: nil) == .stateOnly(.paused))
        }
        for state in [PlayerService.PlaybackState.idle, .paused] {
            #expect(NowPlayingManager.desiredClaim(state: state, hasTrack: false, activeVideo: nil) == .release)
        }
    }

    @Test("An active video claims with its own metadata and state regardless of music state")
    func videoClaims() {
        let playing = NowPlayingManager.ActiveVideoClaim(title: "Video", artist: "Channel", playbackState: .playing)
        #expect(NowPlayingManager.desiredClaim(state: .paused, hasTrack: true, activeVideo: Self.pausedVideo) == Self.pausedClaim)
        #expect(NowPlayingManager.desiredClaim(state: .paused, hasTrack: false, activeVideo: playing)
            == .claim(title: "Video", artist: "Channel", playbackState: .playing))
    }

    @Test("State-only drops Kaset's claim metadata but never foreign metadata")
    func stateOnlyDropsOnlyNativeMetadata() {
        let center = FakeNowPlayingCenter()
        var ownership = NowPlayingManager.apply(Self.pausedClaim, to: center, ownership: .none)
        #expect(center.claim?.title == "Video")

        ownership = NowPlayingManager.apply(.stateOnly(.playing), to: center, ownership: ownership)
        #expect(ownership == .stateOnly)
        #expect(center.claim == nil)
        #expect(center.playbackState == .playing)

        let foreign = FakeNowPlayingCenter()
        foreign.foreignInfo = true
        _ = NowPlayingManager.apply(.stateOnly(.paused), to: foreign, ownership: .claim)
        #expect(foreign.foreignInfo)
        #expect(foreign.playbackState == .paused)
    }

    @Test("Hands-off keeps an existing claim playing and never publishes a new one")
    func handsOff() {
        let empty = FakeNowPlayingCenter()
        #expect(NowPlayingManager.apply(.handsOff, to: empty, ownership: .none) == .none)
        #expect(empty.playbackState == .unknown)

        let center = FakeNowPlayingCenter()
        let ownership = NowPlayingManager.apply(Self.pausedClaim, to: center, ownership: .none)
        #expect(NowPlayingManager.apply(.handsOff, to: center, ownership: ownership) == .claim)
        #expect(center.claim != nil)
        #expect(center.playbackState == .playing)
    }

    @Test("Release stops Kaset's player and clears any claim", arguments: [false, true])
    func release(fromClaim: Bool) {
        let center = FakeNowPlayingCenter()
        let claim = fromClaim ? Self.pausedClaim : .stateOnly(.paused)
        let ownership = NowPlayingManager.apply(claim, to: center, ownership: .none)
        #expect(NowPlayingManager.apply(.release, to: center, ownership: ownership) == .none)
        #expect(center.claim == nil)
        #expect(center.playbackState == .stopped)
    }

    @Test("A video claim hands over to music's state only and stays there")
    func videoClaimHandsOverToMusic() {
        let center = FakeNowPlayingCenter()
        var ownership = NowPlayingManager.apply(Self.pausedClaim, to: center, ownership: .none)
        ownership = NowPlayingManager.apply(.handsOff, to: center, ownership: ownership)
        ownership = NowPlayingManager.apply(.stateOnly(.paused), to: center, ownership: ownership)
        for claim in [NowPlayingManager.NowPlayingClaim.handsOff, .stateOnly(.playing), .stateOnly(.paused)] {
            ownership = NowPlayingManager.apply(claim, to: center, ownership: ownership)
            #expect(ownership == .stateOnly)
            #expect(center.claim == nil)
        }
        #expect(center.playbackState == .paused)
    }

    @Test("State-only music hands back to a video claim with its metadata")
    func stateOnlyHandsBackToVideoClaim() {
        let center = FakeNowPlayingCenter()
        var ownership = NowPlayingManager.apply(.stateOnly(.paused), to: center, ownership: .none)
        ownership = NowPlayingManager.apply(Self.pausedClaim, to: center, ownership: ownership)
        #expect(ownership == .claim)
        #expect(center.claim?.title == "Video")
        #expect(center.playbackState == .paused)
    }

    @Test("Only metadata tagged by Kaset counts as Kaset's claim")
    func nativeClaimTag() {
        let center = MPNowPlayingInfoCenter.default()
        let original = center.nowPlayingInfo
        defer { center.nowPlayingInfo = original }

        center.nowPlayingInfo = [MPMediaItemPropertyTitle: "Web Page", MPNowPlayingInfoPropertyServiceIdentifier: "com.example.other"]
        #expect(!center.hasNativeClaim)
        center.publishNativeClaim(title: "Video", artist: "")
        #expect(center.hasNativeClaim)
        #expect(center.nowPlayingInfo?[MPMediaItemPropertyArtist] == nil)
        center.clearNowPlayingInfo()
        #expect(!center.hasNativeClaim)
    }
}

@MainActor
private final class FakeNowPlayingCenter: NowPlayingInfoPublishing {
    var playbackState: MPNowPlayingPlaybackState = .unknown
    var claim: (title: String, artist: String)?
    var foreignInfo = false

    var hasNativeClaim: Bool {
        self.claim != nil
    }

    func publishNativeClaim(title: String, artist: String) {
        self.foreignInfo = false
        self.claim = (title, artist)
    }

    func clearNowPlayingInfo() {
        self.claim = nil
        self.foreignInfo = false
    }
}
