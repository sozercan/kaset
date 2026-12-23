import CoreGraphics
import Foundation
import MusicStream

enum WebPlaybackReason: String {
    case video = "Video", podcast = "Podcast", airPlay = "AirPlay", ad = "Advertisement", live = "Live stream"
    case preferences = "Playback settings", recovery = "Playback recovery", signInRequired = "Sign-in required"
    case denied = "Stream request denied", noAAC = "No compatible AAC stream", unavailable = "Stream unavailable"
    case network = "Network error", stalled = "Playback stalled", seek = "Seek failed", playback = "Engine error"

    init(error: Error) {
        switch error {
        case MusicStream.Failure.signInRequired, YTMusicError.notAuthenticated: self = .signInRequired
        case MusicStream.Failure.refused, YTMusicError.authExpired: self = .denied
        case MusicStream.Failure.noAAC: self = .noAAC
        case MusicStream.Failure.live: self = .live
        case MusicStream.Failure.ads: self = .ad
        case is URLError, YTMusicError.networkError: self = .network
        default: self = .unavailable
        }
    }
}

extension Song {
    var webPlaybackReason: WebPlaybackReason? {
        self.isLive ? .live : self.isEpisode ? .podcast : nil
    }
}

extension PlayerService {
    var output: any MusicOutput {
        if let nativeAudio {
            return nativeAudio
        }
        return self.webPlayer
    }

    func showAirPlayPicker(at screenPoint: CGPoint? = nil) {
        guard self.nativeAudio != nil || self.webSync.pendingAirPlayPicker != nil else {
            self.webPlayer.showAirPlayPicker(at: screenPoint)
            return
        }
        self.beginMusicPlaybackIntent()
        if self.nativeAudio?.pendingEnd != nil {
            self.transport.markEnded()
        }
        self.webSync.pendingAirPlayPicker = { [webPlayer] in webPlayer.showAirPlayPicker(at: screenPoint) }
        if case let .deferred(resumeAt) = self.binding {
            self.transport.reload(at: resumeAt, playing: false, route: .web(.airPlay))
        } else {
            self.transport.fallbackToWeb(.airPlay)
        }
    }

    func route(for song: Song?) -> MusicPlaybackRoute {
        if let reason = self.requiredWebPlayback(for: song) {
            return .web(reason)
        }
        return self.transport.nativeQuality().map { .native(low: $0 == .low) } ?? .web(.preferences)
    }

    private func requiredWebPlayback(for song: Song?) -> WebPlaybackReason? {
        if self.showVideo {
            return .video
        }
        if let reason = song?.webPlaybackReason {
            return reason
        }
        if self.isAirPlayConnected || self.webSync.pendingAirPlayPicker != nil {
            return .airPlay
        }
        if self.isShowingAd {
            return .ad
        }
        return nil
    }

    func output(_ load: MusicWebLoad) {
        guard case let .native(low) = load.route else {
            self.transport.stopNativeAudio()
            self.webPlayer.load(load)
            return
        }
        if self.nativeAudio?.low != low {
            self.transport.stopNativeAudio()
            self.webPlayer.tearDown()
            self.nativeAudio = NativeMusicPlayback(player: self, low: low, resolve: self.transport.resolveAudio)
        }
        self.nativeAudio?.load(load)
    }

    func audioPreferenceChanged() {
        let route = self.route(for: self.currentTrack)
        guard let load = self.binding.load, !load.route.usesSameEngine(as: route) else { return }
        if self.state == .ended {
            self.transport.unloadEnded()
        } else {
            self.transport.reload(at: self.progress, playing: load.wantsPlayback, route: route)
        }
    }
}

extension MusicTransport {
    func stopNativeAudio() {
        self.player.nativeAudio?.stop()
        self.player.nativeAudio = nil
    }

    func unloadEnded() {
        self.stopNativeAudio()
        self.player.binding = .deferred(resumeAt: 0)
    }

    func fallbackToWeb(_ reason: WebPlaybackReason) {
        guard self.player.nativeAudio != nil, let load = self.player.binding.load else { return }
        guard self.player.state != .ended || self.player.webSync.pendingAirPlayPicker != nil else {
            self.unloadEnded()
            return
        }
        self.reload(at: self.player.resumePosition, playing: load.wantsPlayback, route: .web(reason))
    }
}
