import AVFoundation

@MainActor
final class NativeMusicPlayback: MusicOutput {
    typealias Resolver = @MainActor (String, Bool) async throws -> URL

    private struct Prepared {
        let entryID: UUID
        let videoID: String
        let item: AVPlayerItem
    }

    let engine = AVQueuePlayer()
    private weak var player: PlayerService?
    private let resolve: Resolver
    let low: Bool
    private var playback: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private var prefetch: Task<Void, Never>?
    private var requestedID: UUID?
    private var prepared: Prepared?
    private var lastMovement = ContinuousClock.now
    private var lastPosition: TimeInterval = 0

    init(player: PlayerService, low: Bool, resolve: @escaping Resolver) {
        self.player = player
        self.resolve = resolve
        self.low = low
        self.engine.actionAtItemEnd = .pause
    }

    isolated deinit {
        self.cancelTasks()
    }

    func load(_ load: MusicWebLoad) {
        guard let player else { return }
        let next = self.prepared
        self.cancelTasks()
        self.engine.pause()
        self.setVolume(player.volume)
        if let next, next.entryID == player.playingEntryID, next.videoID == load.videoId,
           self.engine.items().last === next.item, next.item.status != .failed
        {
            self.engine.advanceToNextItem()
            self.monitor(next.item, load: load)
            return
        }
        self.engine.removeAllItems()
        self.playback = Task { [weak self, resolve, low] in
            let url = try? await resolve(load.videoId, low)
            guard !Task.isCancelled, let self, self.isCurrent(load) else { return }
            guard let url else {
                self.fallback()
                return
            }
            let item = AVPlayerItem(url: url)
            self.engine.insert(item, after: nil)
            self.monitor(item, load: load)
        }
    }

    func stop() {
        self.cancelTasks()
        self.engine.pause()
        self.engine.removeAllItems()
    }

    func play() {
        guard let load = self.player?.binding.load, let item = self.engine.currentItem else { return }
        if self.player?.state == .ended {
            self.player?.state = .loading
        }
        self.lastMovement = .now
        self.engine.play()
        self.observeProgress(item, load: load)
    }

    func pause() {
        self.engine.pause()
        guard case .loaded = self.player?.binding else { return }
        self.playback?.cancel()
        if self.player?.state != .ended {
            self.sample()
        }
    }

    func seek(to time: TimeInterval) {
        self.lastMovement = .now
        self.engine.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setVolume(_ volume: Double) {
        self.engine.volume = Float(volume)
    }

    func prepareNext() {
        guard let player, case let .loaded(load) = player.binding, let current = self.engine.currentItem else { return }
        let target = player.webSync.expectedNextEntry()
        guard self.requestedID != target?.id else { return }
        self.prefetch?.cancel()
        if let prepared {
            self.engine.remove(prepared.item)
        }
        self.prepared = nil
        self.requestedID = target?.id
        guard let target else { return }
        self.prefetch = Task { [weak self, resolve, low] in
            guard let url = try? await resolve(target.song.videoId, low), !Task.isCancelled,
                  let self, self.isCurrent(load), self.engine.currentItem === current,
                  self.player?.webSync.expectedNextEntry()?.id == target.id else { return }
            let item = AVPlayerItem(url: url)
            guard self.engine.canInsert(item, after: current) else { return }
            self.engine.insert(item, after: current)
            self.prepared = Prepared(entryID: target.id, videoID: target.song.videoId, item: item)
        }
    }

    private func cancelTasks() {
        self.playback?.cancel()
        self.ending?.cancel()
        self.prefetch?.cancel()
        self.requestedID = nil
        self.prepared = nil
    }

    private func isCurrent(_ load: MusicWebLoad) -> Bool {
        self.player?.nativeAudio === self && self.player?.binding.load?.token == load.token
    }

    private func monitor(_ item: AVPlayerItem, load: MusicWebLoad) {
        let events = NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item)
        self.ending = Task { [weak self] in
            for await _ in events {
                guard !Task.isCancelled, let self, self.isCurrent(load), let player = self.player else { return }
                await player.transport.trackEnded()
            }
        }
        self.lastMovement = .now
        self.lastPosition = load.startAt
        self.observeProgress(item, load: load)
    }

    private func observeProgress(_ item: AVPlayerItem, load: MusicWebLoad) {
        self.playback?.cancel()
        self.playback = Task { [weak self] in
            while !Task.isCancelled, self?.isCurrent(load) == true {
                self?.update(item)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func update(_ item: AVPlayerItem) {
        guard let player, player.state != .ended else { return }
        if item.status == .failed || self.engine.status == .failed {
            self.fallback()
            return
        }
        if case let .loading(load) = player.binding, item.status == .readyToPlay {
            player.binding = .loaded(load)
            if load.startAt > 0 {
                self.seek(to: load.startAt)
            }
            if load.wantsPlayback {
                self.lastMovement = .now
                self.engine.play()
            } else {
                player.updatePlaybackState(isPlaying: false, progress: load.startAt, duration: item.duration.seconds, observedVideoId: load.videoId)
                self.playback?.cancel()
            }
            self.prepareNext()
            return
        }
        if case .loaded = player.binding {
            self.sample()
        }
        if player.binding.wantsPlayback, ContinuousClock.now - self.lastMovement > .seconds(10) {
            self.fallback()
        }
    }

    private func sample() {
        guard let player, case let .loaded(load) = player.binding, let item = self.engine.currentItem else { return }
        let position = item.currentTime().seconds
        guard position.isFinite else { return }
        let duration = item.duration.seconds
        let status = self.engine.timeControlStatus
        let playing = status == .playing && load.wantsPlayback
        if position != self.lastPosition {
            self.lastPosition = position
            self.lastMovement = .now
        }
        player.updatePlaybackState(
            isPlaying: playing, progress: position, duration: duration.isFinite ? duration : 0, observedVideoId: load.videoId,
            isBuffering: status == .waitingToPlayAtSpecifiedRate && load.wantsPlayback
        )
        player.lyricsTimeline.observePlayback(progress: position, isPlaying: playing, rate: 1, videoId: load.videoId, at: .now)
    }

    private func fallback() {
        self.player?.transport.fallbackToWeb()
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
        guard self.nativeAudio != nil else {
            self.webPlayer.showAirPlayPicker(at: screenPoint)
            return
        }
        self.transport.fallbackToWeb(prepareAirPlay: true)
        self.webSync.pendingAirPlayPicker = { [webPlayer] in webPlayer.showAirPlayPicker(at: screenPoint) }
    }

    var preferredNativeQuality: SettingsManager.PlaybackAudioQuality? {
        guard !self.showVideo, self.currentEpisode == nil, !self.isAirPlayConnected else { return nil }
        return self.transport.nativeQuality()
    }

    func route(_ load: MusicWebLoad, webOnly: Bool) {
        guard !webOnly, let quality = self.preferredNativeQuality else {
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
        guard let load = self.binding.load else { return }
        guard let quality = self.preferredNativeQuality else {
            self.transport.fallbackToWeb()
            return
        }
        if self.state != .ended, self.nativeAudio?.low != (quality == .low) {
            self.transport.reload(at: self.progress, playing: load.wantsPlayback)
        }
    }
}
