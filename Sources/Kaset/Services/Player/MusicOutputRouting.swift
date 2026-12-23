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
            self.transport.reload(at: resumeAt, playing: false, webReason: .airPlay)
        } else {
            self.transport.fallbackToWeb(.airPlay)
        }
    }

    var requiredWebPlayback: WebPlaybackReason? {
        self.requiredWebPlayback(for: self.currentTrack)
    }

    func prefersNativeAudio(for song: Song) -> Bool {
        self.requiredWebPlayback(for: song) == nil && self.transport.nativeQuality() != nil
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

    var preferredNativeQuality: SettingsManager.PlaybackAudioQuality? {
        self.requiredWebPlayback == nil ? self.transport.nativeQuality() : nil
    }

    func route(_ load: MusicWebLoad) {
        guard load.webReason == nil, let quality = self.transport.nativeQuality() else {
            self.transport.stopNativeAudio()
            self.webPlayer.load(load)
            return
        }
        let low = quality == .low
        if self.nativeAudio?.low != low {
            self.transport.stopNativeAudio()
            self.webPlayer.tearDown()
            self.nativeAudio = NativeMusicPlayback(player: self, low: low, resolve: self.transport.resolveAudio)
        }
        self.nativeAudio?.load(load)
    }

    func audioPreferenceChanged() {
        let low = self.preferredNativeQuality.map { $0 == .low }
        guard let load = self.binding.load, self.nativeAudio?.low != low else { return }
        if self.state == .ended, self.nativeAudio == nil {
            self.binding = .deferred(resumeAt: 0)
        } else if low == nil || self.state == .ended {
            self.transport.fallbackToWeb(self.requiredWebPlayback ?? .preferences)
        } else {
            self.transport.reload(at: self.progress, playing: load.wantsPlayback)
        }
    }
}

extension MusicTransport {
    func stopNativeAudio() {
        self.player.nativeAudio?.stop()
        self.player.nativeAudio = nil
    }

    func fallbackToWeb(_ reason: WebPlaybackReason) {
        guard self.player.nativeAudio != nil, let load = self.player.binding.load else { return }
        let ended = self.player.state == .ended
        if ended, self.player.webSync.pendingAirPlayPicker == nil {
            self.stopNativeAudio()
            self.player.binding = .deferred(resumeAt: 0)
            return
        }
        self.reload(at: ended ? 0 : self.player.progress, playing: load.wantsPlayback, webReason: reason)
    }
}
