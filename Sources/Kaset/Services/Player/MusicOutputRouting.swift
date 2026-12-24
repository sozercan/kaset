import AppKit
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
        case MusicStream.Failure.noVideo: self = .video
        case MusicStream.Failure.live: self = .live
        case MusicStream.Failure.ads: self = .ad
        case is URLError, YTMusicError.networkError: self = .network
        default: self = .unavailable
        }
    }
}

extension PlayerService {
    func trackVideoId(playing loadedVideoId: String) -> String {
        guard let track = self.currentTrack, track.videoCounterpartId == loadedVideoId else { return loadedVideoId }
        return track.videoId
    }

    func observeLyrics(progress: TimeInterval, isPlaying: Bool, rate: Double = 1, loadedVideoId: String) {
        self.lyricsTimeline.observePlayback(
            progress: progress, isPlaying: isPlaying, rate: rate, videoId: self.trackVideoId(playing: loadedVideoId), at: .now
        )
    }

    var output: any MusicOutput {
        if let nativeAudio {
            return nativeAudio
        }
        return self.webPlayer
    }

    var isAirPlaying: Bool {
        if self.nativeAudio == nil, self.isAirPlayConnected || self.binding.load != nil {
            return self.isAirPlayConnected
        }
        return self.nativeAirPlay.isConnected
    }

    var nativeTransition: NativeTrackTransition {
        self.nativeAirPlay.isConnected ? .gapless : self.transport.nativeTransition()
    }

    var nativeAirPlay: NativeAirPlay {
        self.webSync.nativeAirPlay
    }

    func webAirPlayChanged(isConnected: Bool) {
        if isConnected {
            self.nativeAirPlay.keepRoute()
            self.nativeAirPlay.keepsWebOutput = false
        } else if self.isAirPlayConnected {
            self.confirmWebDisconnect()
        }
        self.isAirPlayConnected = isConnected
        self.resumeOnWebRoute()
    }

    func webHandoffReady() {
        if !(self.isAirPlayConnected && self.nativeAirPlay.isConnected) {
            self.webSync.pendingAirPlayPicker?()
        }
        self.webSync.pendingAirPlayPicker = nil
        self.resumeOnWebRoute()
    }

    private var holdsForPicker: Bool {
        let awaitsPicker = !self.isAirPlayConnected || self.webSync.pendingAirPlayPicker != nil
        return self.nativeAirPlay.isConnected && !self.nativeAirPlay.keepsWebOutput && awaitsPicker
    }

    func requestPlaybackWhileLoading() {
        if self.nativeAudio == nil, self.holdsForPicker {
            self.nativeAirPlay.resumesOnWebRoute = true
        } else {
            self.binding = self.binding.settingPlayback(true)
            self.state = .loading
        }
    }

    private func resumeOnWebRoute() {
        guard case .loaded = self.binding, self.isAirPlayConnected, self.nativeAirPlay.resumesOnWebRoute else { return }
        self.nativeAirPlay.resumesOnWebRoute = false
        if self.state != .ended {
            self.transport.resume()
        }
    }

    private func confirmWebDisconnect() {
        self.nativeAirPlay.webRouteEnded { [weak self] in
            switch self?.binding {
            case .loading, .deferred: false
            default: true
            }
        }
    }

    var intendsPlayback: Bool {
        let resumes = self.nativeAirPlay.isConnected && self.nativeAirPlay.resumesOnWebRoute && self.state != .ended
        return self.binding.wantsPlayback || resumes
    }

    func observeWebOutput(isPlaying: Bool) {
        guard isPlaying, !self.isAirPlayConnected, !self.nativeAirPlay.isConfirmingDisconnect else { return }
        self.nativeAirPlay.keepsWebOutput = true
        self.nativeAirPlay.resumesOnWebRoute = false
    }

    func showAirPlayPicker(from view: NSView?) {
        let startsNative = self.binding.load == nil && self.preferredNativeQuality != nil
        if let view, self.nativeAudio != nil || startsNative, self.nativeAirPlay.showPicker(in: view) {
            return
        }
        self.showAirPlayPicker(at: view.flatMap(\.screenCenter))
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
            self.transport.reload(at: resumeAt, playing: self.intendsPlayback, webReason: .airPlay)
        } else {
            self.transport.fallbackToWeb(.airPlay)
        }
    }

    var requiredWebPlayback: WebPlaybackReason? {
        if self.currentEpisode != nil {
            return .podcast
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
        self.nativeAirPlay.resumesOnWebRoute = false
        guard load.webReason == nil, let quality = self.transport.nativeQuality() else {
            let load = self.leavingNativeAirPlay(load)
            if self.nativeAirPlay.isConfirmingDisconnect {
                self.confirmWebDisconnect()
            }
            self.transport.stopNativeAudio()
            self.webPlayer.load(load)
            return
        }
        self.nativeAirPlay.keepRoute()
        self.nativeAirPlay.keepsWebOutput = false
        let low = quality == .low
        if self.nativeAudio?.low != low {
            self.transport.stopNativeAudio()
            self.webPlayer.tearDown()
            self.nativeAudio = NativeMusicPlayback(player: self, low: low)
        }
        self.nativeAudio?.load(load)
    }

    private func leavingNativeAirPlay(_ load: MusicWebLoad) -> MusicWebLoad {
        guard self.holdsForPicker else { return load }
        self.nativeAirPlay.resumesOnWebRoute = load.wantsPlayback
        var load = load
        load.wantsPlayback = false
        self.binding = .loading(load)
        self.state = .paused
        self.webSync.pendingAirPlayPicker = { [webPlayer, nativeAirPlay] in
            webPlayer.showAirPlayPicker(at: nativeAirPlay.screenPoint)
        }
        return load
    }

    func audioPreferenceChanged() {
        let low = self.preferredNativeQuality.map { $0 == .low }
        guard self.binding.load != nil, self.nativeAudio?.low != low else { return }
        if self.state == .ended, self.nativeAudio == nil {
            self.binding = .deferred(resumeAt: 0)
        } else if low == nil || self.state == .ended {
            self.transport.fallbackToWeb(self.requiredWebPlayback ?? .preferences)
        } else {
            self.transport.reload(at: self.progress, playing: self.intendsPlayback)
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
