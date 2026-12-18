import AVFoundation
import MusicStream
import Observation

struct NativeAudioStream {
    typealias Refresh = @MainActor () async throws -> NativeAudioStream

    struct Info: Equatable {
        enum Source {
            case guest, account
        }

        let bitrate: Int
        let source: Source
    }

    let url: URL
    let info: Info
    var refresh: Refresh?
}

@MainActor
@Observable
final class NativePlaybackStatistics {
    enum Next {
        case loading, queued, ready, unavailable
    }

    var stream: NativeAudioStream.Info?
    private(set) var next: Next?
    private(set) var transition: NativeTrackTransition?
    @ObservationIgnored private var observation: NSKeyValueObservation?
    @ObservationIgnored private weak var item: AVPlayerItem?

    func preparing(_ transition: NativeTrackTransition?) {
        self.observation = nil
        self.item = nil
        self.transition = transition
        self.next = transition == nil ? nil : .loading
    }

    func observe(_ item: AVPlayerItem?) {
        guard let item else {
            self.next = .unavailable
            return
        }
        self.item = item
        self.observation = item.observe(\.status, options: [.initial, .new]) { [weak self, weak item] _, _ in
            Task { @MainActor in
                guard let self, let item, self.item === item else { return }
                switch item.status {
                case .readyToPlay: self.next = .ready
                case .failed: self.next = .unavailable
                default: self.next = self.transition?.style == .gapless ? .queued : .loading
                }
            }
        }
    }
}

enum WebPlaybackReason: Equatable {
    case video, podcast, airPlay, ad, live, preferences, recovery
    case signInRequired, denied, noAAC, playerScript, unavailable, network, stalled, seek, playback

    init(error: Error) {
        switch error {
        case MusicStream.Failure.signInRequired, YTMusicError.notAuthenticated: self = .signInRequired
        case MusicStream.Failure.refused, YTMusicError.authExpired: self = .denied
        case MusicStream.Failure.noAAC: self = .noAAC
        case MusicStream.Failure.playerScript: self = .playerScript
        case MusicStream.Failure.live: self = .live
        case MusicStream.Failure.ads: self = .ad
        case is URLError, YTMusicError.networkError: self = .network
        default: self = .unavailable
        }
    }
}
