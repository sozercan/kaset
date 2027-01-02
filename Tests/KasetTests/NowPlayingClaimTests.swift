import AppKit
import MediaPlayer
import Testing
@testable import Kaset

@Suite("Now playing claim", .serialized, .tags(.service))
@MainActor
struct NowPlayingClaimTests {
    private static let pausedVideo = NowPlayingManager.ActiveVideoClaim(title: "Video", artist: "Channel", playbackState: .paused)
    private static let pausedClaim = NowPlayingManager.NowPlayingClaim.claim(title: "Video", artist: "Channel", playbackState: .paused)

    @Test("Music playback states stay released or hands-off without publishing state-only entries")
    func desiredClaimForMusic() {
        for state in [PlayerService.PlaybackState.loading, .buffering] {
            #expect(NowPlayingManager.desiredClaim(state: state, activeVideo: nil) == .handsOff)
        }
        for state in [PlayerService.PlaybackState.playing, .paused, .ended, .idle, .error("boom")] {
            #expect(NowPlayingManager.desiredClaim(state: state, activeVideo: nil) == .release)
        }
    }

    @Test("An active video claims with its own metadata and state regardless of music state")
    func videoClaims() {
        let playing = NowPlayingManager.ActiveVideoClaim(title: "Video", artist: "Channel", playbackState: .playing)
        #expect(NowPlayingManager.desiredClaim(state: .paused, activeVideo: Self.pausedVideo) == Self.pausedClaim)
        #expect(NowPlayingManager.desiredClaim(state: .playing, activeVideo: playing)
            == .claim(title: "Video", artist: "Channel", playbackState: .playing))
    }

    @Test("Music state transitions never write to the system center from an unowned state")
    func musicStaysUnownedWithoutWrites() {
        let center = FakeNowPlayingCenter()
        var ownership: NowPlayingManager.NativeNowPlayingOwnership = .none
        let states: [PlayerService.PlaybackState] = [.idle, .loading, .buffering, .playing, .paused, .playing, .ended, .error("boom"), .idle]
        for state in states {
            let claim = NowPlayingManager.desiredClaim(state: state, activeVideo: nil)
            ownership = NowPlayingManager.apply(claim, to: center, ownership: ownership)
            #expect(ownership == .none)
            #expect(center.claim == nil)
        }
        #expect(center.playbackState == .unknown)
        #expect(center.playbackStateWrites == 0)
        #expect(center.clearCalls == 0)
    }

    @Test("Hands-off keeps an existing video claim playing and never publishes a new one")
    func handsOff() {
        let empty = FakeNowPlayingCenter()
        #expect(NowPlayingManager.apply(.handsOff, to: empty, ownership: .none) == .none)
        #expect(empty.playbackState == .unknown)
        #expect(empty.playbackStateWrites == 0)

        let center = FakeNowPlayingCenter()
        let ownership = NowPlayingManager.apply(Self.pausedClaim, to: center, ownership: .none)
        #expect(NowPlayingManager.apply(.handsOff, to: center, ownership: ownership) == .claim)
        #expect(center.claim != nil)
        #expect(center.playbackState == .playing)
    }

    @Test("Loading WebKit withdraws the playing native music timeline without a state-only entry")
    func nativeMusicToWebKit() {
        let center = FakeNowPlayingCenter()
        let native = NowPlayingManager.apply(Self.musicClaim(elapsed: 12), to: center, ownership: .none)
        #expect(center.timeline?.rate == 1)

        let loading = NowPlayingManager.desiredClaim(state: .loading, activeVideo: nil)
        let handoff = NowPlayingManager.apply(loading, to: center, ownership: native)
        #expect(handoff == .none)
        #expect(center.timeline == nil)
        #expect(center.claim == nil)
        #expect(center.playbackState == .stopped)

        let foreign = FakeNowPlayingCenter()
        foreign.foreignInfo = true
        #expect(NowPlayingManager.apply(loading, to: foreign, ownership: native) == .none)
        #expect(foreign.foreignInfo)
        #expect(foreign.playbackState == .unknown)
    }

    @Test("Release stops Kaset's claim, ignores foreign metadata, and skips repeat writes", arguments: [false, true])
    func release(isMusicTimeline: Bool) {
        let center = FakeNowPlayingCenter()
        let claim = isMusicTimeline ? Self.musicClaim(elapsed: 8) : Self.pausedClaim
        let ownership = NowPlayingManager.apply(claim, to: center, ownership: .none)
        #expect(NowPlayingManager.apply(.release, to: center, ownership: ownership) == .none)
        #expect(center.claim == nil)
        #expect(center.playbackState == .stopped)
        let writes = center.playbackStateWrites
        let clears = center.clearCalls
        #expect(NowPlayingManager.apply(.release, to: center, ownership: .none) == .none)
        #expect(center.playbackStateWrites == writes)
        #expect(center.clearCalls == clears)

        let foreign = FakeNowPlayingCenter()
        foreign.foreignInfo = true
        #expect(NowPlayingManager.apply(.release, to: foreign, ownership: ownership) == .none)
        #expect(foreign.foreignInfo)
        #expect(foreign.playbackState == .unknown)
    }

    @Test("A video claim hands over to released music and stays unowned")
    func videoClaimHandsOverToMusic() {
        let center = FakeNowPlayingCenter()
        var ownership = NowPlayingManager.apply(Self.pausedClaim, to: center, ownership: .none)
        ownership = NowPlayingManager.apply(.handsOff, to: center, ownership: ownership)
        ownership = NowPlayingManager.apply(.release, to: center, ownership: ownership)
        #expect(ownership == .none)
        #expect(center.claim == nil)
        #expect(center.playbackState == .stopped)
        let writes = center.playbackStateWrites
        for claim in [NowPlayingManager.NowPlayingClaim.handsOff, .release] {
            ownership = NowPlayingManager.apply(claim, to: center, ownership: ownership)
            #expect(ownership == .none)
            #expect(center.claim == nil)
        }
        #expect(center.playbackStateWrites == writes)
    }

    @Test("Released music hands back to a video claim with its metadata")
    func releasedMusicHandsBackToVideoClaim() {
        let center = FakeNowPlayingCenter()
        var ownership = NowPlayingManager.apply(.release, to: center, ownership: .none)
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

    @Test("Native music publishes timing to the system and a video replaces it without stale values")
    func systemTimeline() {
        let center = MPNowPlayingInfoCenter.default()
        let original = center.nowPlayingInfo
        defer { center.nowPlayingInfo = original }

        center.publishNativeClaim(title: "Track", artist: "Artist", timeline: .init(duration: 115, elapsed: 12.5, rate: 1))
        #expect(center.hasNativeClaim)
        #expect(center.nowPlayingInfo?[MPMediaItemPropertyArtist] as? String == "Artist")
        #expect(center.nowPlayingInfo?[MPMediaItemPropertyPlaybackDuration] as? Double == 115)
        #expect(center.nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double == 12.5)
        #expect(center.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 1)

        center.publishNativeClaim(title: "Track", artist: "Artist", timeline: .init(duration: 0, elapsed: 40, rate: 0))
        #expect(center.nowPlayingInfo?[MPMediaItemPropertyPlaybackDuration] == nil)
        #expect(center.nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double == 40)
        #expect(center.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 0)

        center.publishNativeClaim(title: "Video", artist: "Channel")
        #expect(center.nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] == nil)
        #expect(center.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] == nil)
    }

    @Test("Normal clock movement is extrapolated while seeks, buffering and duration changes are published")
    func timelineUpdates() {
        let first = Self.musicClaim(elapsed: 3)
        #expect(Self.musicClaim(elapsed: 5).continuesPlayback(from: first, after: .seconds(2)))
        #expect(!Self.musicClaim(elapsed: 20).continuesPlayback(from: first, after: .seconds(2)))
        #expect(!Self.musicClaim(elapsed: 1).continuesPlayback(from: first, after: .seconds(2)))
        #expect(!Self.musicClaim(elapsed: 5, rate: 0).continuesPlayback(from: first, after: .seconds(2)))
        #expect(!Self.musicClaim(elapsed: 5, duration: 120).continuesPlayback(from: first, after: .seconds(2)))
        #expect(!Self.pausedClaim.continuesPlayback(from: first, after: .seconds(2)))

        let center = FakeNowPlayingCenter()
        _ = NowPlayingManager.apply(first, to: center, ownership: .none)
        #expect(center.timeline == NowPlayingTimeline(duration: 90, elapsed: 3, rate: 1))
        _ = NowPlayingManager.apply(.release, to: center, ownership: .musicTimeline)
        #expect(center.timeline == nil)
        #expect(center.playbackState == .stopped)
    }

    @Test("Artwork reaches the system once it loads, and a video replaces it")
    func artwork() async {
        let center = MPNowPlayingInfoCenter.default()
        let original = center.nowPlayingInfo
        defer { center.nowPlayingInfo = original }
        let image = NSImage(size: NSSize(width: 60, height: 60))
        let timeline = NowPlayingTimeline(duration: 90, elapsed: 3, rate: 1)
        let bare = NowPlayingManager.NowPlayingClaim.claim(title: "Song", artist: "Artist", playbackState: .playing, timeline: timeline)
        let covered = NowPlayingManager.NowPlayingClaim.claim(title: "Song", artist: "Artist", playbackState: .playing, timeline: timeline, artwork: image)
        #expect(!covered.continuesPlayback(from: bare, after: .zero))
        #expect(covered.continuesPlayback(from: covered, after: .zero))

        let ownership = NowPlayingManager.apply(covered, to: center, ownership: .none)
        let rendered = await Task.detached {
            let published = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork
            return published?.image(at: CGSize(width: 60, height: 60)) != nil
        }.value
        #expect(rendered)
        _ = NowPlayingManager.apply(Self.pausedClaim, to: center, ownership: ownership)
        #expect(center.nowPlayingInfo?[MPMediaItemPropertyArtwork] == nil)
    }

    @Test("Artwork belongs to its own track and falls back when the larger cover is missing")
    func artworkLoading() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artwork = NowPlayingArtwork(cache: ImageCache(directory: directory))
        let cover = directory.appending(path: "cover.tiff")
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        try #require(bitmap.tiffRepresentation).write(to: cover)
        var songs = PlayerHarness.songs("a", "b")
        songs[0].thumbnailURL = cover
        artwork.load(for: songs[0])
        #expect(await eventually { artwork.image(for: songs[0]) != nil })
        #expect(artwork.image(for: songs[1]) == nil)
        #expect(artwork.image(for: nil) == nil)

        songs[0].thumbnailURL = URL(string: "https://lh3.googleusercontent.com/mock=w120-h120-l90-rj")
        #expect(NowPlayingArtwork.urls(for: songs[0]).map(\.absoluteString) == [
            "https://lh3.googleusercontent.com/mock=w600-h600-l90-rj",
            "https://lh3.googleusercontent.com/mock=w120-h120-l90-rj",
            "https://i.ytimg.com/vi/a/hqdefault.jpg",
        ])
    }

    private static func musicClaim(elapsed: Double, duration: Double = 90, rate: Double = 1) -> NowPlayingManager.NowPlayingClaim {
        .claim(title: "Song", artist: "Artist", playbackState: .playing, timeline: .init(duration: duration, elapsed: elapsed, rate: rate))
    }
}

@MainActor
private final class FakeNowPlayingCenter: NowPlayingInfoPublishing {
    var playbackState: MPNowPlayingPlaybackState = .unknown {
        didSet { self.playbackStateWrites += 1 }
    }

    var playbackStateWrites = 0
    var clearCalls = 0
    var claim: (title: String, artist: String)?
    var timeline: NowPlayingTimeline?
    var artwork: NSImage?
    var foreignInfo = false

    var hasNativeClaim: Bool {
        self.claim != nil
    }

    func publishNativeClaim(title: String, artist: String, timeline: NowPlayingTimeline?, artwork: NSImage?) {
        self.foreignInfo = false
        self.claim = (title, artist)
        self.timeline = timeline
        self.artwork = artwork
    }

    func clearNowPlayingInfo() {
        self.clearCalls += 1
        self.claim = nil
        self.timeline = nil
        self.artwork = nil
        self.foreignInfo = false
    }
}
