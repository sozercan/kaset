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
        case MusicStream.Failure.live: self = .live
        case MusicStream.Failure.ads: self = .ad
        case is URLError, YTMusicError.networkError: self = .network
        default: self = .unavailable
        }
    }
}

extension PlayerService {
    var output: any MusicOutput {
        if let nativeAudio {
            return nativeAudio
        }
        return self.webPlayer
    }

    var volume: Double {
        self.airPlayVolumeControl?.volume ?? self.localVolume
    }

    var volumeReceiverName: String? {
        guard let route = self.airPlayVolumeControl, route.volume != nil else { return nil }
        return route.receiverName ?? String(localized: "AirPlay")
    }

    var volumeLabel: String {
        [self.volumeReceiverName, String(localized: "Volume")].compactMap(\.self).joined(separator: ", ")
    }

    private var airPlayVolumeControl: NativeAirPlay? {
        let airPlay = self.nativeAirPlay
        guard airPlay.isConnected else { return nil }
        let eligible = self.nativeAudio.map { airPlay.isRouting($0.engine) } ?? self.canPreselectNativeAirPlay
        return eligible ? airPlay : nil
    }

    func beginVolumeAdjustment(restoring level: Double? = nil) {
        if self.airPlayVolumeControl?.volume == nil, self.localVolume > 0 {
            self.volumeBeforeMute = level ?? self.localVolume
        }
    }

    fileprivate func adjustAirPlayVolume(_ change: NativeAirPlay.VolumeChange) -> Bool {
        let awaitsFirstItem = self.nativeAudio?.hasInstalledItem != true
        return self.airPlayVolumeControl?.adjustVolume(change, preserveMuteOnStartup: awaitsFirstItem) == true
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
            self.nativeAirPlay.cancelStartupMute()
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

    private var canPreselectNativeAirPlay: Bool {
        self.binding.load == nil && self.preferredNativeQuality != nil
    }

    func showAirPlayPicker(from view: NSView?) {
        if let view, self.nativeAudio != nil || self.canPreselectNativeAirPlay, self.nativeAirPlay.showPicker(in: view) {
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
        if self.showVideo {
            return .video
        }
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
            if let audio = self.nativeAudio {
                if audio.hasInstalledItem || !self.nativeAirPlay.isRouting(audio.engine) {
                    self.nativeAirPlay.cancelStartupMute()
                }
                audio.stop()
            }
            self.webPlayer.tearDown()
            self.nativeAudio = NativeMusicPlayback(player: self, low: low, resolve: self.transport.resolveAudio)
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
    func setVolume(_ value: Double) {
        let volume = min(1, max(0, value))
        guard !self.player.adjustAirPlayVolume(.set(Float(volume))) else { return }
        self.setLocalVolume(volume)
    }

    func toggleMute() {
        let player = self.player
        guard !player.adjustAirPlayVolume(.toggleMute) else { return }
        if player.localVolume == 0 {
            self.setLocalVolume(player.volumeBeforeMute > 0 ? min(1, player.volumeBeforeMute) : 1)
        } else {
            player.volumeBeforeMute = player.localVolume > 0 ? player.localVolume : 1
            self.setLocalVolume(0)
        }
    }

    private func setLocalVolume(_ volume: Double) {
        self.player.nativeAirPlay.cancelStartupMute()
        self.player.localVolume = volume
        self.player.output.setVolume(volume)
        self.player.session.savePreferences()
    }

    func stopNativeAudio() {
        self.player.nativeAirPlay.cancelStartupMute()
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
