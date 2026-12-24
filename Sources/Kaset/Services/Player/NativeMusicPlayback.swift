import AVFoundation
import Observation

@MainActor
@Observable
final class NativeMusicPlayback: MusicOutput {
    typealias Resolver = @MainActor (String, Bool) async throws -> NativeAudioStream
    typealias VideoResolver = @MainActor (String) async throws -> NativeAudioStream

    enum NextStatus: String {
        case loading = "Loading…", ready = "Ready", unavailable = "Unavailable"
    }

    private(set) var stream: NativeAudioStream?
    private(set) var engine = AVQueuePlayer()
    private(set) var showsVideo = false
    private var readiness: NSKeyValueObservation?
    private weak var player: PlayerService?
    private let resolve: Resolver
    let low: Bool
    var stallTimeout: Duration = .seconds(10)
    var reportTick: Duration = .seconds(1)
    private var resolution: Task<Void, Never>?
    private var seeking: Task<Void, Never>?
    private var playback: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private(set) var pendingEnd: MusicPlaybackIntent?
    private var prefetch: Task<Void, Never>?
    private var requested: NativeNextTrack.Target?
    private(set) var prepared: NativeNextTrack?
    private var lastMovement = ContinuousClock.now
    private var lastPosition: TimeInterval = 0
    private var reported: (token: String, play: UUID)?

    init(player: PlayerService, low: Bool) {
        self.player = player
        self.resolve = player.transport.resolveAudio
        self.low = low
        self.engine.actionAtItemEnd = .pause
        player.nativeAirPlay.route(self.engine)
    }

    isolated deinit {
        self.cancelTasks()
    }

    func load(_ load: MusicWebLoad) {
        guard let player else { return }
        self.showsVideo = player.showVideo
        let promoted = self.showsVideo ? nil : self.takeNext(entryID: player.playingEntryID, videoID: load.videoId)
        let restartFade = promoted?.isFading == true && self.pendingEnd != player.currentMusicPlaybackIntent
        self.cancelTasks()
        if promoted == nil || !load.wantsPlayback || load.startAt > 0 || restartFade {
            self.engine.pause()
        }
        self.engine.allowsExternalPlayback = self.showsVideo
        self.setVolume(player.volume)
        self.lastMovement = .now
        self.lastPosition = load.startAt
        self.stream = promoted?.stream
        self.observeProgress(load)
        if let promoted {
            self.monitor(promoted.item, load: load)
            if load.startAt == 0, restartFade || (!promoted.isFading && promoted.item.currentTime().seconds > 0.5) {
                self.startSeek(to: 0)
            }
            self.update()
            return
        }
        self.engine.removeAllItems()
        self.resolution = Task { [weak self, resolve, resolveVideo = player.transport.resolveVideo, showsVideo, low] in
            do {
                let stream = showsVideo ? try await resolveVideo(load.videoId) : try await resolve(load.videoId, low)
                guard !Task.isCancelled, let self, self.isCurrent(load) else { return }
                self.stream = stream
                let item = AVPlayerItem(url: stream.url)
                self.engine.insert(item, after: nil)
                self.monitor(item, load: load)
            } catch {
                guard !Task.isCancelled, let self, self.isCurrent(load) else { return }
                self.player?.transport.fallbackToWeb(WebPlaybackReason(error: error))
            }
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
        self.prepared?.pause()
        self.engine.pause()
        guard let player, case let .loaded(load) = player.binding else { return }
        self.playback?.cancel()
        if player.state == .ended {
            self.endReport()
            self.seeking?.cancel()
            self.seeking = nil
            player.observeLyrics(progress: player.duration, isPlaying: false, loadedVideoId: load.videoId)
        } else {
            self.sample()
        }
    }

    func seek(to time: TimeInterval) {
        self.pendingEnd = nil
        if self.prepared?.isFading == true {
            self.clearNext()
        }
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
                self.player?.transport.fallbackToWeb(.seek)
                return
            }
            self.lastPosition = position
            self.prepareNext()
            if self.player?.binding.wantsPlayback == true {
                self.play()
            } else {
                self.sample()
            }
        }
    }

    func setVolume(_ volume: Double) {
        if let prepared {
            prepared.setVolume(Float(volume))
        } else {
            self.engine.volume = Float(volume)
        }
    }
}

extension NativeMusicPlayback {
    var next: (status: NextStatus, transition: NativeTrackTransition)? {
        guard let requested else { return nil }
        let status: NextStatus = switch self.prepared?.status {
        case .readyToPlay: .ready
        case .failed: .unavailable
        case nil where self.prefetch == nil: .unavailable
        default: .loading
        }
        return (status, requested.transition)
    }

    func prepareNext() {
        guard !self.showsVideo, let player, case let .loaded(load) = player.binding, let current = self.engine.currentItem else { return }
        if player.repeatMode == .one, current === self.prepared?.item {
            player.transport.reload(at: 0, playing: load.wantsPlayback)
            return
        }
        let target = player.webSync.expectedNextEntry().map {
            NativeNextTrack.Target(entryID: $0.id, videoID: $0.song.videoId, transition: player.nativeTransition)
        }
        guard self.requested != target else { return }
        if let prepared, prepared.item === current || prepared.isFading,
           prepared.target.entryID == target?.entryID, prepared.target.videoID == target?.videoID
        {
            return
        }
        self.clearNext()
        guard let target, self.pendingEnd == nil, player.state != .ended, self.seeking == nil else { return }
        self.requested = target
        self.prefetch = Task { [weak self, resolve, low] in
            let stream = try? await resolve(target.videoID, low)
            guard !Task.isCancelled, let self, self.isCurrent(load), self.engine.currentItem === current,
                  self.player?.webSync.expectedNextEntry()?.id == target.entryID else { return }
            self.prepared = stream.flatMap { NativeNextTrack(target: target, stream: $0, engine: self.engine) }
            self.player?.nativeAirPlay.route(self.prepared?.incoming)
            self.prefetch = nil
        }
    }

    func routeChanged() {
        if self.prepared?.isFading == true, self.player?.nativeAirPlay.isConnected == true {
            self.clearNext()
        }
        self.player?.nativeAirPlay.route(self.engine)
        self.player?.nativeAirPlay.route(self.prepared?.incoming)
        self.prepareNext()
    }

    private func takeNext(entryID: UUID?, videoID: String) -> NativeNextTrack? {
        guard let prepared, prepared.target.entryID == entryID, prepared.target.videoID == videoID,
              let engine = prepared.promote() else { return nil }
        self.prepared = nil
        self.engine = engine
        return prepared
    }

    var canKeepGuestStream: Bool {
        guard self.stream?.requiresAccount == false else { return false }
        guard let prepared, prepared.stream.requiresAccount else { return true }
        return self.engine.currentItem !== prepared.item
    }

    var gaplessHandoff: (entry: QueueEntry, position: TimeInterval)? {
        guard let prepared, self.engine.currentItem === prepared.item,
              let entry = self.player?.webSync.expectedNextEntry(),
              entry.id == prepared.target.entryID, entry.song.videoId == prepared.target.videoID else { return nil }
        let position = prepared.item.currentTime().seconds
        return (entry, position.isFinite ? max(0, position) : 0)
    }

    func discardAccountPrefetch(restart: Bool) {
        guard self.prefetch != nil || self.prepared?.stream.requiresAccount == true else { return }
        self.clearNext()
        if restart {
            self.prepareNext()
        }
    }

    private func clearNext() {
        self.prefetch?.cancel()
        self.prefetch = nil
        self.requested = nil
        self.prepared?.discard()
        self.prepared = nil
    }

    private func cancelTasks() {
        self.resolution?.cancel()
        self.seeking?.cancel()
        self.seeking = nil
        self.playback?.cancel()
        self.ending?.cancel()
        self.pendingEnd = nil
        self.readiness = nil
        self.clearNext()
    }

    private func isCurrent(_ load: MusicWebLoad) -> Bool {
        self.player?.nativeAudio === self && self.player?.binding.load?.token == load.token
    }

    private func monitor(_ item: AVPlayerItem, load: MusicWebLoad) {
        self.readiness = item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.isCurrent(load) else { return }
                self.update()
            }
        }
        let events = NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item)
        self.ending = Task { [weak self] in
            for await _ in events {
                guard !Task.isCancelled, let self, self.isCurrent(load), let player = self.player else { return }
                guard self.seeking == nil else { continue }
                self.endReport()
                self.playback?.cancel()
                player.observeLyrics(progress: player.duration, isPlaying: false, loadedVideoId: load.videoId)
                if player.binding.wantsPlayback {
                    player.state = .loading
                }
                if self.prepared == nil {
                    self.clearNext()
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

    func endReport() {
        self.reported = nil
    }

    private func report(_ load: MusicWebLoad) {
        guard self.reported?.token != load.token, let player, player.state != .ended else { return }
        let begin = player.transport.reportPlay
        let play = UUID()
        self.reported = (load.token, play)
        Task { [weak self, tick = self.reportTick] in
            await NativePlayReporter.run(load.videoId, tick: tick, begin: begin) {
                guard let self, self.isCurrent(load), self.reported?.play == play else { return nil }
                return self.player?.progress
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
            player.transport.fallbackToWeb(.stalled)
            return
        }
        guard let item = self.engine.currentItem, item !== self.prepared?.item else { return }
        if item.status == .failed || self.engine.status == .failed {
            player.transport.fallbackToWeb(.playback)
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
            player.updatePlaybackState(isPlaying: false, progress: load.startAt, duration: duration.isFinite ? duration : 0, observedVideoId: player.trackVideoId(playing: load.videoId))
            self.playback?.cancel()
        } else if self.seeking == nil {
            if self.engine.rate == 0 {
                self.engine.play()
            }
            self.sample()
        }
        self.prepareNext()
    }

    private func sample() {
        guard self.seeking == nil, let player, case let .loaded(load) = player.binding,
              let item = self.engine.currentItem, item !== self.prepared?.item else { return }
        let position = item.currentTime().seconds
        guard position.isFinite else { return }
        let duration = item.duration.seconds
        let status = self.engine.timeControlStatus
        let playing = status == .playing && load.wantsPlayback
        if playing {
            self.prepared?.playIfNeeded(remaining: duration - position, duration: duration)
            self.report(load)
        }
        if position != self.lastPosition {
            self.lastPosition = position
            self.lastMovement = .now
        }
        player.updatePlaybackState(
            isPlaying: playing, progress: position, duration: duration.isFinite ? duration : 0, observedVideoId: player.trackVideoId(playing: load.videoId),
            isBuffering: status == .waitingToPlayAtSpecifiedRate && load.wantsPlayback
        )
        player.observeLyrics(progress: position, isPlaying: playing, loadedVideoId: load.videoId)
    }
}
