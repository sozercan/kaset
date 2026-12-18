import Foundation

@MainActor
protocol MusicOutput: AnyObject {
    func play()
    func pause()
    func seek(to time: TimeInterval)
    func setVolume(_ volume: Double)
}

@MainActor
protocol MusicWebPlaying: MusicOutput {
    func load(_ load: MusicWebLoad)
    func injectNext(videoId: String, after sourceVideoId: String)
    func tearDown()
    func rebuildForAuthDataStoreChange(usesCookieFreeDataStore: Bool)
    func showAirPlayPicker(at screenPoint: CGPoint?)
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
