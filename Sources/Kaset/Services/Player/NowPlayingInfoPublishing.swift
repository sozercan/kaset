import MediaPlayer

@MainActor
protocol NowPlayingInfoPublishing: AnyObject {
    var playbackState: MPNowPlayingPlaybackState { get set }
    var hasNativeClaim: Bool { get }
    func publishNativeClaim(title: String, artist: String)
    func clearNowPlayingInfo()
}

extension MPNowPlayingInfoCenter: NowPlayingInfoPublishing {
    static let nativeClaimServiceIdentifier = "com.sertacozercan.Kaset.native-now-playing-claim"

    var hasNativeClaim: Bool {
        self.nowPlayingInfo?[MPNowPlayingInfoPropertyServiceIdentifier] as? String == Self.nativeClaimServiceIdentifier
    }

    func publishNativeClaim(title: String, artist: String) {
        var info = [MPMediaItemPropertyTitle: title, MPNowPlayingInfoPropertyServiceIdentifier: Self.nativeClaimServiceIdentifier]
        if !artist.isEmpty {
            info[MPMediaItemPropertyArtist] = artist
        }
        self.nowPlayingInfo = info
    }

    func clearNowPlayingInfo() {
        self.nowPlayingInfo = nil
    }
}
