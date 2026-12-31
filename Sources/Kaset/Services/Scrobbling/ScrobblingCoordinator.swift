import Foundation
import Observation

@MainActor
@Observable
final class ScrobblingCoordinator {
    @MainActor
    struct Options {
        var queue = ScrobbleQueue()
        var unknownDurationParseDelay: Duration = .seconds(2)
        var mixParseTimeout: Duration = .seconds(10)
        var flushDelay: Duration = .seconds(30)
        var now: @MainActor () -> Date = Date.init
    }

    let services: [any ScrobbleServiceProtocol]
    let queue: ScrobbleQueue
    private let player: PlayerService
    private let settings: SettingsManager
    private let parser: MixTracklistParser?
    private let options: Options
    private var observation: UUID?
    private var play: TrackPlay?
    private var graceTask: Task<Void, Never>?
    private var parseTask: Task<Void, Never>?
    private var nowPlayingTask: Task<Void, Never>?
    private var flushTask: Task<Void, Never>?
    private var finalizations: [UUID: (task: Task<Void, Never>, fallback: [ScrobbleTrack])] = [:]

    init(
        playerService: PlayerService,
        services: [any ScrobbleServiceProtocol],
        mixTracklistParser: MixTracklistParser? = nil,
        settingsManager: SettingsManager = .shared,
        options: Options = Options()
    ) {
        self.player = playerService
        self.services = services
        self.parser = mixTracklistParser
        self.settings = settingsManager
        self.options = options
        self.queue = options.queue
    }

    private var recordingServices: [any ScrobbleServiceProtocol] {
        self.services.filter { self.settings.isServiceEnabled($0.serviceName) && $0.authState != .disconnected }
    }

    private var eligibleServices: [any ScrobbleServiceProtocol] {
        self.recordingServices.filter(\.authState.isConnected)
    }

    private var thresholds: ScrobbleThresholds {
        ScrobbleThresholds(percent: self.settings.scrobblePercentThreshold, minSeconds: self.settings.scrobbleMinSeconds)
    }

    func restoreAuthState() {
        self.services.forEach { $0.restoreSession() }
    }

    func startMonitoring() {
        guard self.observation == nil else { return }
        let token = UUID()
        self.observation = token
        self.observe(token)
        self.scheduleGrace()
        self.pollPlayerState()
        self.scheduleFlush()
    }

    func stopMonitoring(finalizeCurrentTrack: Bool = false) {
        if finalizeCurrentTrack {
            self.finishPlay()
        }
        self.observation = nil
        self.cancelLiveTasks()
        if var play, case .parsing = play.detection {
            play.detection = .idle
            self.play = play
        }
        self.flushTask?.cancel()
        self.flushTask = nil
    }

    func prepareForTermination(timeout: Duration = .seconds(3)) async {
        self.stopMonitoring(finalizeCurrentTrack: true)
        let deadline = ContinuousClock.now + timeout
        while !self.finalizations.isEmpty, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        for finalization in self.finalizations.values {
            finalization.task.cancel()
            finalization.fallback.forEach { self.queue.enqueue($0, for: Set(self.recordingServices.map(\.serviceName))) }
        }
        self.finalizations.removeAll()
    }

    func pollPlayerState() {
        guard self.observation != nil, !self.recordingServices.isEmpty else { return }
        guard let track = self.player.currentTrack else {
            self.finishPlay()
            return
        }
        if self.play?.matches(track) != true {
            let sameVideo = self.play?.song.videoId == track.videoId
            self.finishPlay()
            self.startPlay(track, requiredObservation: sameVideo ? self.player.playbackStateObservationSequence + 1 : nil)
        }
        guard var play, self.accept(&play) else { return }
        play.song = track
        play.history.record(progress: self.player.progress, isPlaying: self.player.isPlaying, at: self.options.now())
        if self.player.duration > 0 {
            play.playerDuration = self.player.duration
        }
        self.play = play
        self.startParseIfNeeded()
        self.apply(finalizing: false)
    }

    private func observe(_ token: UUID) {
        guard self.observation == token else { return }
        withObservationTracking {
            _ = self.player.currentTrack
            _ = (self.player.isPlaying, self.player.progress, self.player.duration)
            _ = (self.player.playbackStateVideoId, self.player.playbackStateObservationSequence)
            _ = (self.recordingServices.count, self.eligibleServices.count)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.observation == token else { return }
                self.pollPlayerState()
                self.scheduleFlush()
                self.observe(token)
            }
        }
    }

    private func accept(_ play: inout TrackPlay) -> Bool {
        guard self.player.playbackStateVideoId == play.song.videoId else { return false }
        if let required = play.requiredObservation {
            guard self.player.playbackStateObservationSequence >= required else { return false }
            play.requiredObservation = nil
        }
        return true
    }

    private func startPlay(_ track: Song, requiredObservation: Int?) {
        self.play = TrackPlay(
            song: track,
            history: PlaybackHistory(startedAt: self.options.now(), progress: self.player.progress),
            requiredObservation: requiredObservation,
            graceDeadline: .now + self.options.unknownDurationParseDelay
        )
        self.scheduleGrace()
    }

    private func scheduleGrace() {
        guard let play, !play.graceElapsed else { return }
        let deadline = play.graceDeadline
        self.graceTask?.cancel()
        self.graceTask = Task { [weak self] in
            try? await Task.sleep(until: deadline)
            guard !Task.isCancelled else { return }
            self?.pollPlayerState()
        }
    }

    private func startParseIfNeeded() {
        guard let parser, var play, play.needsParse else { return }
        let videoId = play.song.videoId
        let parse = Task { await parser.parseTracklist(videoId: videoId) }
        play.detection = .parsing(parse)
        self.play = play
        let timeout = self.options.mixParseTimeout
        self.parseTask = Task { [weak self] in
            let tracklist = await parse.value(timeout: timeout)
            guard !Task.isCancelled, let self, self.play?.id == play.id else { return }
            self.play?.detection = .parsed(tracklist)
            self.pollPlayerState()
        }
    }

    private func apply(finalizing: Bool) {
        guard var play else { return }
        let kind = play.kind(hasParser: self.parser != nil, finalizing: finalizing)
        self.enqueueScrobbles(of: &play, kind: kind)
        if !finalizing, self.player.isPlaying,
           let announcement = play.announcement(for: kind, progress: self.player.progress, thresholds: self.thresholds),
           announcement.key != play.announced
        {
            play.announced = announcement.key
            self.announce(announcement.track)
        }
        self.play = play
    }

    private func enqueueScrobbles(of play: inout TrackPlay, kind: TrackPlay.Kind) {
        let scrobbles = play.scrobbles(for: kind, thresholds: self.thresholds)
        let fresh = scrobbles.filter { !play.enqueued.contains($0.key) }
        guard !fresh.isEmpty else { return }
        for (key, track) in fresh.sorted(by: { $0.value.timestamp < $1.value.timestamp }) {
            play.enqueued.insert(key)
            self.queue.enqueue(track, for: Set(self.recordingServices.map(\.serviceName)))
        }
        self.scheduleFlush()
    }

    private func announce(_ track: ScrobbleTrack) {
        self.nowPlayingTask?.cancel()
        let services = self.eligibleServices
        self.nowPlayingTask = Task {
            for service in services {
                do {
                    try await service.updateNowPlaying(track)
                } catch {
                    DiagnosticsLogger.scrobbling.debug("Now playing failed for \(service.serviceName): \(error.localizedDescription)")
                }
            }
        }
    }

    private func finishPlay() {
        guard let play else { return }
        self.apply(finalizing: true)
        self.cancelLiveTasks()
        self.play = nil
        guard case .pending = play.kind(hasParser: self.parser != nil, finalizing: true),
              let parser, play.history.hasPlayback
        else { return }
        self.deferFinalization(of: play, parser: parser)
    }

    private func deferFinalization(of play: TrackPlay, parser: MixTracklistParser) {
        var fallbackPlay = play
        fallbackPlay.detection = .parsed(nil)
        let fallback = fallbackPlay.scrobbles(for: .regular, thresholds: self.thresholds).values.sorted { $0.timestamp < $1.timestamp }
        let parse: Task<MixTracklist?, Never> = if case let .parsing(task) = play.detection {
            task
        } else {
            Task { [videoId = play.song.videoId] in await parser.parseTracklist(videoId: videoId) }
        }
        let id = UUID()
        let timeout = self.options.mixParseTimeout
        let task = Task { [weak self] in
            let tracklist = await parse.value(timeout: timeout)
            guard !Task.isCancelled, let self else { return }
            self.finalizations[id] = nil
            var finished = play
            finished.detection = .parsed(tracklist)
            self.enqueueScrobbles(of: &finished, kind: finished.kind(hasParser: true, finalizing: true))
        }
        self.finalizations[id] = (task, fallback)
    }

    private func cancelLiveTasks() {
        [self.graceTask, self.parseTask, self.nowPlayingTask].forEach { $0?.cancel() }
        self.graceTask = nil
        self.parseTask = nil
        self.nowPlayingTask = nil
    }

    private func scheduleFlush() {
        guard self.observation != nil, !self.eligibleServices.isEmpty, !self.queue.isEmpty else {
            self.flushTask?.cancel()
            self.flushTask = nil
            return
        }
        guard self.flushTask == nil else { return }
        let delay = self.options.flushDelay
        self.flushTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            await self.queue.flush(to: self.eligibleServices)
            guard !Task.isCancelled else { return }
            self.flushTask = nil
            self.scheduleFlush()
        }
    }
}
