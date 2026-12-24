import AppKit
import MediaPlayer

struct NowPlayingTimeline: Equatable {
    let duration: TimeInterval
    let elapsed: TimeInterval
    let rate: Double
}

@MainActor
protocol NowPlayingInfoPublishing: AnyObject {
    var playbackState: MPNowPlayingPlaybackState { get set }
    var hasNativeClaim: Bool { get }
    func publishNativeClaim(title: String, artist: String, timeline: NowPlayingTimeline?, artwork: NSImage?)
    func clearNowPlayingInfo()
}

extension MPNowPlayingInfoCenter: NowPlayingInfoPublishing {
    static let nativeClaimServiceIdentifier = "com.sertacozercan.Kaset.native-now-playing-claim"

    var hasNativeClaim: Bool {
        self.nowPlayingInfo?[MPNowPlayingInfoPropertyServiceIdentifier] as? String == Self.nativeClaimServiceIdentifier
    }

    func publishNativeClaim(title: String, artist: String, timeline: NowPlayingTimeline? = nil, artwork: NSImage? = nil) {
        var info: [String: NSObject] = [
            MPMediaItemPropertyTitle: title as NSString,
            MPNowPlayingInfoPropertyServiceIdentifier: Self.nativeClaimServiceIdentifier as NSString,
        ]
        if !artist.isEmpty {
            info[MPMediaItemPropertyArtist] = artist as NSString
        }
        if let artwork {
            info[MPMediaItemPropertyArtwork] = Self.mediaItemArtwork(artwork)
        }
        if let timeline {
            if timeline.duration.isFinite, timeline.duration > 0 {
                info[MPMediaItemPropertyPlaybackDuration] = NSNumber(value: timeline.duration)
            }
            if timeline.elapsed.isFinite {
                info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = NSNumber(value: max(0, timeline.elapsed))
            }
            info[MPNowPlayingInfoPropertyPlaybackRate] = NSNumber(value: timeline.rate)
        }
        self.nowPlayingInfo = info
    }

    nonisolated static func mediaItemArtwork(_ image: NSImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    func clearNowPlayingInfo() {
        self.nowPlayingInfo = nil
    }
}
