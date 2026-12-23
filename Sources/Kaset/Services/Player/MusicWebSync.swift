import Foundation

@MainActor
final class MusicWebSync {
    enum Injection: Equatable {
        case none
        case pending(videoId: String, attempt: Int)
        case confirmed(videoId: String)
        case failed(videoId: String)

        var videoId: String? {
            switch self {
            case .none: nil
            case let .pending(videoId, _), let .confirmed(videoId), let .failed(videoId): videoId
            }
        }
    }

    static let maxInjectionAttempts = 5

    var handoffTimeout: Duration = .seconds(3)
    var adStallGrace: Duration = .seconds(15)
    var injectionRetryDelay: Duration = .seconds(2)

    let startRecovery: MusicStartRecovery
    let nativeAirPlay = NativeAirPlay()
    var pendingAirPlayPicker: (() -> Void)?
    private unowned let player: PlayerService
    private(set) var injection: Injection = .none
    private var retryTask: Task<Void, Never>?
    private var handoffTask: Task<Void, Never>?
    private var endingToken: String?
    private var lastAdProgress: (value: TimeInterval, at: ContinuousClock.Instant)?

    init(player: PlayerService) {
        self.player = player
        self.startRecovery = MusicStartRecovery(player: player)
        self.nativeAirPlay.onChange = { [weak player] in player?.nativeAudio?.routeChanged() }
    }

    var isHandingOff: Bool {
        self.handoffTask != nil
    }

    var isAdProgressing: Bool {
        self.player.isShowingAd && self.lastAdProgress.map { ContinuousClock.now - $0.at < self.adStallGrace } ?? false
    }

    func resetLoad() {
        self.retryTask?.cancel()
        self.retryTask = nil
        self.handoffTask?.cancel()
        self.handoffTask = nil
        self.endingToken = nil
        self.injection = .none
        self.lastAdProgress = nil
        self.startRecovery.reset()
    }

    func handle(_ event: MusicBridgeEvent) {
        guard self.player.nativeAudio == nil else { return }
        switch event {
        case let .state(state):
            self.apply(state)
        case let .ended(token, videoId):
            self.handleEnded(token: token, videoId: videoId)
        case let .remote(command):
            NowPlayingManager.shared.receive(command)
        case let .airPlay(isConnected):
            self.player.webAirPlayChanged(isConnected: isConnected)
        case let .injection(videoId, confirmed, sourceNotReady):
            self.handleInjectionResult(videoId: videoId, confirmed: confirmed, sourceNotReady: sourceNotReady)
        }
    }

    func contentProcessTerminated() {
        guard self.player.nativeAudio == nil else { return }
        self.player.webAirPlayChanged(isConnected: false)
        self.recoverWebPlayback()
    }

    private func recoverWebPlayback() {
        let player = self.player
        let reason = player.binding.load?.webReason ?? player.requiredWebPlayback
            ?? (player.transport.nativeQuality() == nil ? .preferences : .recovery)
        player.transport.reload(at: player.progress, playing: player.wantsPlaybackAfterRecovery, webReason: reason)
    }

    func navigationFailed() {
        guard self.player.nativeAudio == nil, self.player.binding.load != nil else { return }
        self.resetLoad()
        self.player.binding = .deferred(resumeAt: self.player.progress)
        if self.player.state != .ended {
            self.player.state = .paused
        }
    }

    func syncInjection() {
        if let native = self.player.nativeAudio {
            native.prepareNext()
            return
        }
        guard case let .loaded(load) = self.player.binding, let next = self.expectedNextEntry() else {
            self.retryTask?.cancel()
            self.injection = .none
            return
        }
        guard self.injection.videoId != next.song.videoId else { return }
        self.inject(next.song.videoId, after: load.videoId, attempt: 1)
    }

    private func apply(_ state: MusicWebState) {
        let player = self.player
        guard let load = player.binding.load, state.token == load.token else {
            if player.isPendingRestoredLoadDeferred, state.isPlaying {
                player.webPlayer.pause()
            }
            return
        }
        player.isShowingAd = state.isAd
        if state.isAd {
            self.recordAdProgress(state.progress)
            player.lyricsTimeline.holdPosition(at: .now)
            return
        }
        switch player.binding {
        case .loading where state.videoId == load.videoId && state.hasReadyMedia:
            self.confirm(load, state: state)
        case .loaded where state.videoId == load.videoId:
            self.applyClock(state)
        case .loaded:
            self.handleDrift(state, load: load)
        default:
            return
        }
        self.startRecovery.observe(state)
    }

    private func confirm(_ load: MusicWebLoad, state: MusicWebState) {
        let player = self.player
        player.binding = .loaded(load)
        if load.startAt > 0.5 {
            player.webPlayer.seek(to: load.startAt)
        }
        if !load.wantsPlayback {
            player.webPlayer.pause()
        } else if !state.isPlaying {
            player.webPlayer.play()
        }
        self.applyClock(state, progress: load.startAt > 0.5 ? load.startAt : state.progress)
        self.pendingAirPlayPicker?()
        self.pendingAirPlayPicker = nil
        self.syncInjection()
    }

    private func applyClock(_ state: MusicWebState, progress: TimeInterval? = nil) {
        let player = self.player
        let wantsPlayback = player.binding.wantsPlayback
        let videoId = player.currentTrack.flatMap { $0.videoCounterpartId == state.videoId ? $0.videoId : nil } ?? state.videoId
        if state.isPlaying, !wantsPlayback {
            player.webPlayer.pause()
        }
        player.observeWebOutput(isPlaying: state.isPlaying && wantsPlayback)
        player.updatePlaybackState(
            isPlaying: state.isPlaying && wantsPlayback,
            progress: progress ?? state.progress,
            duration: state.duration,
            observedVideoId: videoId
        )
        player.lyricsTimeline.observePlayback(
            progress: progress ?? state.progress,
            isPlaying: state.isPlaying && wantsPlayback,
            rate: state.playbackRate,
            videoId: videoId,
            at: .now
        )
        player.library.applyWebMetadata(state)
    }

    private func handleDrift(_ state: MusicWebState, load: MusicWebLoad) {
        let player = self.player
        if case let .confirmed(expected) = self.injection, expected == state.videoId,
           let next = self.expectedNextEntry(), next.song.videoId == expected
        {
            self.resetLoad()
            player.transport.adopt(next, .web(token: load.token))
            self.applyClock(state)
            self.syncInjection()
            player.transport.syncVideoRecording()
            return
        }
        guard !self.isHandingOff else { return }
        let nearEnd = player.duration > 0 && player.progress >= player.duration - 3
        if nearEnd || player.state == .ended {
            self.endTrack(load)
        } else {
            self.recoverWebPlayback()
        }
    }

    private func handleEnded(token: String, videoId: String) {
        let player = self.player
        guard case let .loaded(load) = player.binding, load.token == token, load.videoId == videoId, !self.isHandingOff else { return }
        guard case let .confirmed(expected) = self.injection, self.expectedNextEntry()?.song.videoId == expected else {
            self.endTrack(load)
            return
        }
        player.state = .loading
        self.handoffTask = Task { [player] in
            await player.webSync.awaitHandoff(load)
        }
    }

    private func endTrack(_ load: MusicWebLoad) {
        Task { [player = self.player] in
            await player.webSync.finishTrack(load)
        }
    }

    private func finishTrack(_ load: MusicWebLoad) async {
        guard self.endingToken != load.token, self.player.binding.load?.token == load.token else { return }
        self.endingToken = load.token
        await self.player.transport.trackEnded()
        if self.endingToken == load.token {
            self.endingToken = nil
        }
    }

    private func awaitHandoff(_ load: MusicWebLoad) async {
        repeat {
            do {
                try await Task.sleep(for: self.handoffTimeout)
            } catch {
                return
            }
        } while self.isAdProgressing
        self.handoffTask = nil
        await self.finishTrack(load)
    }

    private func recordAdProgress(_ progress: TimeInterval) {
        guard self.lastAdProgress?.value != progress else { return }
        self.lastAdProgress = (progress, .now)
    }

    func expectedNextEntry() -> QueueEntry? {
        let player = self.player
        guard player.nativeAudio != nil || player.preferredNativeQuality == nil,
              player.repeatMode != .one,
              let entry = player.playbackQueue.entry(after: player.queueEntryIDOwningCurrentPlayback, wrapping: player.repeatMode == .all),
              entry.id != player.playingEntryID, player.nativeAudio != nil || entry.song.videoId != player.currentTrack?.videoId
        else { return nil }
        return entry
    }

    private func inject(_ videoId: String, after sourceVideoId: String, attempt: Int) {
        self.retryTask?.cancel()
        self.injection = .pending(videoId: videoId, attempt: attempt)
        self.player.webPlayer.injectNext(videoId: videoId, after: sourceVideoId)
    }

    private func handleInjectionResult(videoId: String, confirmed: Bool, sourceNotReady: Bool) {
        guard case let .pending(expected, attempt) = self.injection, expected == videoId else { return }
        guard !confirmed else {
            self.injection = .confirmed(videoId: videoId)
            return
        }
        guard sourceNotReady, attempt < Self.maxInjectionAttempts else {
            self.injection = .failed(videoId: videoId)
            return
        }
        self.retryTask = Task { [player = self.player] in
            try? await Task.sleep(for: self.injectionRetryDelay)
            guard !Task.isCancelled, self.injection == .pending(videoId: videoId, attempt: attempt),
                  case let .loaded(load) = player.binding
            else { return }
            self.inject(videoId, after: load.videoId, attempt: attempt + 1)
        }
    }
}
