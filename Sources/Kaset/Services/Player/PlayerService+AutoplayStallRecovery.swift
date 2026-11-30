import Foundation

extension PlayerService {
    struct AutoplayStallSnapshot: Equatable {
        let nativeGeneration: UInt64
        let videoId: String?
    }

    nonisolated static let autoplayStallRecoveryDelays: [Duration] = [
        .milliseconds(1500),
        .seconds(3),
        .seconds(6),
        .seconds(12),
    ]

    nonisolated static let autoplayStallStartWindow: TimeInterval = 3

    var isAutoplayStalled: Bool {
        guard self.shouldAutoplayPlaybackDocument,
              !self.isExplicitPauseIntentActive,
              !self.isStoppingPlayback,
              !self.isShowingAd,
              self.progress < Self.autoplayStallStartWindow
        else { return false }
        return self.state == .loading || self.state == .paused || self.state == .idle
    }

    var autoplayStallSnapshot: AutoplayStallSnapshot {
        AutoplayStallSnapshot(
            nativeGeneration: self.currentNativeMusicPlaybackGeneration,
            videoId: self.pendingPlayVideoId ?? self.currentTrack?.videoId
        )
    }

    func scheduleAutoplayStallRecovery(
        delays: [Duration] = PlayerService.autoplayStallRecoveryDelays
    ) {
        self.autoplayStallRecoveryTask?.cancel()
        guard self.isAutoplayStalled else {
            self.autoplayStallRecoveryTask = nil
            return
        }
        let snapshot = self.autoplayStallSnapshot
        self.autoplayStallRecoveryTask = Task { @MainActor [weak self] in
            for delay in delays {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                guard self.autoplayStallSnapshot == snapshot, self.isAutoplayStalled else { break }
                self.logger.info("Autoplay stalled after load; requesting native playback")
                if let action = self.autoplayStallRecoveryPlayAction {
                    action()
                } else {
                    SingletonPlayerWebView.shared.play()
                }
            }
            guard !Task.isCancelled else { return }
            self?.autoplayStallRecoveryTask = nil
        }
    }

    nonisolated static let autoplayStallUnexpectedPauseLimit = 2

    func scheduleAutoplayStallRecoveryAfterUnexpectedPause() {
        guard self.isAutoplayStalled, self.autoplayStallRecoveryTask == nil else { return }
        let snapshot = self.autoplayStallSnapshot
        let previousCount = self.autoplayStallUnexpectedPauseCount
        let count = previousCount?.snapshot == snapshot ? previousCount?.count ?? 0 : 0
        guard count < Self.autoplayStallUnexpectedPauseLimit else { return }
        self.autoplayStallUnexpectedPauseCount = (snapshot, count + 1)
        self.scheduleAutoplayStallRecovery()
    }

    func cancelAutoplayStallRecovery() {
        self.autoplayStallRecoveryTask?.cancel()
        self.autoplayStallRecoveryTask = nil
    }
}
