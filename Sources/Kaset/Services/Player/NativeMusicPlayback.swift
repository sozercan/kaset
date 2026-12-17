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
    var stallTimeout: Duration = .seconds(10)
    private var resolution: Task<Void, Never>?
    private var seeking: Task<Void, Never>?
    private var playback: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private(set) var pendingEnd: MusicPlaybackIntent?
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
        self.lastMovement = .now
        self.lastPosition = load.startAt
        self.observeProgress(load)
        if let next, next.entryID == player.playingEntryID, next.videoID == load.videoId,
           self.engine.items().last === next.item, next.item.status != .failed
        {
            self.engine.advanceToNextItem()
            self.monitor(next.item, load: load)
            return
        }
        self.engine.removeAllItems()
        self.resolution = Task { [weak self, resolve, low] in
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
        self.player?.lyricsTimeline.holdPosition(at: .now)
        self.engine.removeAllItems()
    }

    func play() {
        guard let load = self.player?.binding.load, self.engine.currentItem != nil else { return }
        if let pendingEnd {
            self.player?.state = .loading
            if pendingEnd != self.player?.currentMusicPlaybackIntent {
                self.player?.progress = 0
                self.seek(to: 0)
            }
            return
        }
        if self.player?.state == .ended {
            self.player?.state = .loading
        }
        if self.playback?.isCancelled != false {
            self.lastMovement = .now
            self.observeProgress(load)
        }
        if self.seeking == nil {
            self.engine.play()
        }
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
        self.pendingEnd = nil
        self.lastMovement = .now
        self.startSeek(to: time)
    }

    private func startSeek(to time: TimeInterval) {
        guard let load = self.player?.binding.load else { return }
        self.seeking?.cancel()
        self.engine.pause()
        self.player?.lyricsTimeline.holdPosition(at: .now)
        if self.player?.isPlaying == true {
            self.player?.state = .buffering
        }
        self.seeking = Task { [weak self, engine] in
            guard !Task.isCancelled else { return }
            let target = CMTime(seconds: time, preferredTimescale: 600)
            let finished = await engine.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled, let self, self.isCurrent(load) else { return }
            self.seeking = nil
            let position = engine.currentTime().seconds
            guard finished, abs(position - time) < 0.5 else {
                self.fallback()
                return
            }
            self.lastPosition = position
            if self.player?.binding.wantsPlayback == true {
                self.play()
            } else {
                self.sample()
            }
        }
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
        self.resolution?.cancel()
        self.seeking?.cancel()
        self.seeking = nil
        self.playback?.cancel()
        self.ending?.cancel()
        self.pendingEnd = nil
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
                guard self.seeking == nil else { continue }
                self.playback?.cancel()
                if player.binding.wantsPlayback {
                    player.state = .loading
                }
                self.pendingEnd = player.currentMusicPlaybackIntent
                await player.transport.trackEnded()
                if self.isCurrent(load), let end = self.pendingEnd {
                    self.pendingEnd = nil
                    if !player.acceptsMusicPlaybackIntent(end) {
                        player.transport.markEnded()
                    }
                }
            }
        }
    }

    private func observeProgress(_ load: MusicWebLoad) {
        self.playback?.cancel()
        self.playback = Task { [weak self] in
            while !Task.isCancelled, self?.isCurrent(load) == true {
                self?.update()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func update() {
        guard let player, player.state != .ended else { return }
        if !player.binding.wantsPlayback {
            self.lastMovement = .now
        } else if ContinuousClock.now - self.lastMovement > self.stallTimeout {
            self.fallback()
            return
        }
        guard let item = self.engine.currentItem else { return }
        if item.status == .failed || self.engine.status == .failed {
            self.fallback()
            return
        }
        if case let .loading(load) = player.binding, item.status == .readyToPlay {
            self.ready(load, duration: item.duration.seconds)
            return
        }
        self.sample()
    }

    private func ready(_ load: MusicWebLoad, duration: TimeInterval) {
        guard let player else { return }
        player.binding = .loaded(load)
        if load.startAt > 0 {
            self.startSeek(to: load.startAt)
        }
        if !load.wantsPlayback {
            player.updatePlaybackState(isPlaying: false, progress: load.startAt, duration: duration.isFinite ? duration : 0, observedVideoId: load.videoId)
            self.playback?.cancel()
        } else if self.seeking == nil {
            self.engine.play()
        }
        self.prepareNext()
    }

    private func sample() {
        guard self.seeking == nil, let player, case let .loaded(load) = player.binding, let item = self.engine.currentItem else { return }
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
        guard self.nativeAudio != nil || self.webSync.pendingAirPlayPicker != nil else {
            self.webPlayer.showAirPlayPicker(at: screenPoint)
            return
        }
        if self.nativeAudio?.pendingEnd != nil {
            self.beginMusicPlaybackIntent()
            self.transport.markEnded()
        }
        self.webSync.pendingAirPlayPicker = { [webPlayer] in webPlayer.showAirPlayPicker(at: screenPoint) }
        if case let .deferred(resumeAt) = self.binding {
            self.transport.reload(at: resumeAt, playing: false, webOnly: true)
        } else {
            self.transport.fallbackToWeb()
        }
    }

    var preferredNativeQuality: SettingsManager.PlaybackAudioQuality? {
        guard !self.showVideo, self.currentEpisode == nil, !self.isAirPlayConnected, self.webSync.pendingAirPlayPicker == nil, !self.isShowingAd else { return nil }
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
