import Foundation

@MainActor
final class MusicStartRecovery {
    private struct Attempt: Equatable {
        let token: String
        let videoId: String

        init(_ load: MusicWebLoad) {
            self.token = load.token
            self.videoId = load.videoId
        }
    }

    static let startWindow: TimeInterval = 3

    var delays: [Duration] = [.milliseconds(1500), .seconds(3), .seconds(6), .seconds(12)]

    private unowned let player: PlayerService
    private var observed: MusicWebState?
    private var current: Attempt?
    private var retries = 0
    private var settled: Attempt?
    private var task: Task<Void, Never>?

    init(player: PlayerService) {
        self.player = player
    }

    var isRetryScheduled: Bool {
        self.task != nil
    }

    var isStalled: Bool {
        guard case let .loaded(load) = self.player.binding, load.wantsPlayback,
              !self.player.isShowingAd, self.player.state != .ended, self.settled != Attempt(load),
              let state = self.observed, state.token == load.token, state.videoId == load.videoId,
              !state.isPlaying, state.progress < load.startAt + Self.startWindow
        else { return false }
        return true
    }

    func observe(_ state: MusicWebState) {
        self.observed = state
        guard let load = self.player.binding.load, state.token == load.token, state.videoId == load.videoId else { return }
        let attempt = Attempt(load)
        if self.current != attempt {
            self.cancel()
            self.current = attempt
            self.retries = 0
        }
        if state.isPlaying, state.progress >= load.startAt + Self.startWindow {
            self.settled = attempt
        }
        guard self.isStalled, self.task == nil, self.retries < self.delays.count else { return }
        self.scheduleRetries(for: attempt)
    }

    func resumeIfStalled() {
        guard self.isStalled else { return }
        DiagnosticsLogger.player.info("Resuming a track that did not start while the app was inactive")
        self.player.webPlayer.play()
    }

    func retire() {
        guard let load = self.player.binding.load else { return }
        self.settled = Attempt(load)
        self.cancel()
    }

    func reset() {
        self.cancel()
        self.current = nil
        self.retries = 0
        self.settled = nil
        self.observed = nil
    }

    private func cancel() {
        self.task?.cancel()
        self.task = nil
    }

    private func scheduleRetries(for attempt: Attempt) {
        self.task = Task { [weak self] in
            while let delay = self?.nextDelay(for: attempt) {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                guard self.current == attempt, self.isStalled else { break }
                self.retries += 1
                DiagnosticsLogger.player.info("Track did not start after loading; requesting native playback")
                self.player.webPlayer.play()
            }
            guard !Task.isCancelled else { return }
            self?.task = nil
        }
    }

    private func nextDelay(for attempt: Attempt) -> Duration? {
        guard self.current == attempt, self.retries < self.delays.count else { return nil }
        return self.delays[self.retries]
    }
}
