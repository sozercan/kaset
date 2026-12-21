import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class YouTubeVideoPlayback {
    enum Phase: Equatable {
        case idle
        case loading
        case live
        case deferred
    }

    private enum PendingSeek {
        case position(Double)
        case end
    }

    private(set) var video: YouTubeVideo?
    private(set) var phase = Phase.idle
    private(set) var intent = YouTubePlaybackIntent.pause(explicit: true)
    private(set) var isPlaying = false
    private(set) var progress: Double = 0
    private(set) var duration: Double = 0
    private(set) var isShowingAd = false
    private(set) var isLive = false
    private(set) var watchActivity: UUID?
    private(set) var watchConclusion: UUID?
    private(set) var lastVideoEnd: YouTubeVideoEnd?
    @ObservationIgnored var clock = YouTubeIntentClock()
    @ObservationIgnored var willStart: (@MainActor () -> Void)?
    @ObservationIgnored var onVideoChange: (@MainActor () -> Void)?
    @ObservationIgnored var prepare: (@MainActor () -> Void)?
    @ObservationIgnored private(set) var isConcluded = false
    @ObservationIgnored private var pendingSeek: PendingSeek?
    @ObservationIgnored private var contentProgress: Double = 0
    @ObservationIgnored private var relativeSeek: (target: Double, at: ContinuousClock.Instant)?
    @ObservationIgnored private var loadingTimeout: Task<Void, Never>?
    @ObservationIgnored private let controller: any YouTubeWatchPlaybackControlling
    @ObservationIgnored private let options: YouTubeVideoOptions
    @ObservationIgnored private let loadingTimeoutDuration: Duration

    init(controller: any YouTubeWatchPlaybackControlling, options: YouTubeVideoOptions, loadingTimeout: Duration) {
        self.controller = controller
        self.options = options
        self.loadingTimeoutDuration = loadingTimeout
    }

    var resumePoint: Double? {
        switch self.pendingSeek {
        case let .position(seconds): seconds
        case .end: nil
        case nil: self.isConcluded || self.contentProgress <= 0 ? nil : self.contentProgress
        }
    }

    func start(_ video: YouTubeVideo, at startAt: Double?) {
        self.video = video
        self.intent = .play
        self.isShowingAd = false
        self.resetVideoState(video.videoId)
        self.pendingSeek = startAt.map(PendingSeek.position)
        self.watchActivity = UUID()
        self.isConcluded = false
        self.setPhase(.loading)
        self.prepare?()
        self.controller.load(videoId: video.videoId, resumeAt: startAt)
    }

    func clear() {
        if self.video != nil, self.progress > 0, self.conclude() {
            self.watchActivity = UUID()
        }
        self.video = nil
        self.setPhase(.idle)
        self.intent = .pause(explicit: true)
        self.isPlaying = false
        self.isShowingAd = false
        self.resetVideoState(nil)
    }

    func switchIdentity() {
        guard self.video != nil else { return }
        if self.intent.wantsPlayback {
            self.reload()
        } else {
            self.prepare?()
            self.setPhase(.deferred)
        }
    }

    func recoverAfterProcessTermination() {
        self.isPlaying = false
        self.switchIdentity()
    }

    func deferReload() {
        guard self.video != nil else { return }
        self.intent = .pause(explicit: true)
        self.isPlaying = false
        self.setPhase(.deferred)
    }

    func toggle(issuedAt: Double) {
        if self.isPlaying || self.intent.awaitsPlayback {
            self.pause()
        } else {
            self.resume(issuedAt: issuedAt)
        }
    }

    func resume(issuedAt: Double) {
        self.intent = .resume(issuedAt: issuedAt)
        if self.phase == .deferred {
            self.reload()
        } else {
            self.willStart?()
            self.controller.play()
        }
    }

    func pause() {
        self.intent = .pause(explicit: true)
        self.isPlaying = false
        if self.controller.cancelPendingLoad(), self.video != nil {
            self.setPhase(.deferred)
        } else if self.phase == .loading {
            self.setPhase(.live)
        }
        self.controller.pause()
    }

    func seek(to time: Double) {
        self.relativeSeek = nil
        self.applySeek(to: time)
    }

    func seekRelative(by delta: Double) {
        guard self.video != nil else { return }
        let now = ContinuousClock.now
        let base = self.relativeSeek.flatMap { now - $0.at <= .seconds(1) ? $0.target : nil } ?? self.progress
        let target = self.clamped(base + delta)
        self.relativeSeek = (target, now)
        self.applySeek(to: target)
    }

    func seekSettled(videoId: String, target: Double) {
        guard videoId == self.video?.videoId, case let .position(seconds) = self.pendingSeek, abs(seconds - target) < 0.001 else { return }
        self.pendingSeek = nil
    }

    @discardableResult
    func end(videoId: String?, eventIssuedAt: Double?) -> Bool {
        guard let video, videoId == nil || videoId == video.videoId, !self.isShowingAd, !self.isConcluded else { return false }
        if let eventIssuedAt {
            guard !self.clock.isStale(eventAt: eventIssuedAt) else { return false }
            self.clock.observe(eventAt: eventIssuedAt)
        }
        self.conclude()
        self.isPlaying = false
        self.intent = self.intent == .pause(explicit: true) ? self.intent : .pause(explicit: false)
        self.pendingSeek = nil
        if self.phase == .loading {
            self.setPhase(.live)
        }
        self.watchActivity = UUID()
        if eventIssuedAt != nil {
            self.lastVideoEnd = YouTubeVideoEnd(videoId: videoId ?? video.videoId)
        }
        return true
    }

    @discardableResult
    func conclude() -> Bool {
        guard !self.isConcluded else { return false }
        self.isConcluded = true
        self.watchConclusion = UUID()
        return true
    }

    private func applySeek(to time: Double) {
        guard time.isFinite, let video else { return }
        let target = self.clamped(time)
        guard video.isLive || self.isLive || self.duration <= 0 || target < self.duration - 0.5 else {
            self.seekToEnd()
            return
        }
        self.pendingSeek = .position(target)
        self.progress = target
        guard self.phase != .deferred else { return }
        self.controller.seekWithRecovery(to: target, videoId: video.videoId)
    }

    private func seekToEnd() {
        self.progress = self.duration
        self.contentProgress = self.duration
        self.relativeSeek = nil
        self.intent = .pause(explicit: true)
        self.isPlaying = false
        if self.phase != .deferred {
            self.setPhase(.live)
            self.controller.cancelPendingRecoverySeek()
            self.controller.seek(to: max(0, self.duration - 0.5))
            self.controller.pause()
        }
        self.end(videoId: nil, eventIssuedAt: nil)
        self.pendingSeek = self.phase == .deferred ? .end : nil
    }

    private func clamped(_ time: Double) -> Double {
        self.duration > 0 ? min(max(time, 0), self.duration) : max(time, 0)
    }

    private func reload() {
        guard let videoId = self.video?.videoId else { return }
        self.willStart?()
        self.prepare?()
        self.options.invalidateMedia()
        self.controller.load(videoId: videoId, resumeAt: self.resumePoint)
        if case .end = self.pendingSeek {
            self.pendingSeek = nil
        }
        self.isPlaying = false
        self.setPhase(.loading)
    }

    private func resetVideoState(_ videoId: String?) {
        self.onVideoChange?()
        self.progress = 0
        self.duration = 0
        self.isLive = false
        self.pendingSeek = nil
        self.contentProgress = 0
        self.relativeSeek = nil
        self.options.reset(videoId: videoId)
    }

    private func setPhase(_ phase: Phase) {
        self.phase = phase
        self.loadingTimeout?.cancel()
        guard phase == .loading else { return }
        let duration = self.loadingTimeoutDuration
        self.loadingTimeout = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self else { return }
            _ = self.controller.cancelPendingLoad()
            self.deferReload()
        }
    }

    @ObservationIgnored private let logger = DiagnosticsLogger.player
}

extension YouTubeVideoPlayback {
    func update(_ update: YouTubePlaybackUpdate) {
        let isSuppressed = update.isPlaying && self.intent == .pause(explicit: true)
        defer {
            if isSuppressed {
                self.controller.pause()
            }
        }
        guard let video else { return }
        let isPlaying = update.isPlaying && !isSuppressed
        if self.phase == .deferred {
            let sameVideo = update.videoId == nil || update.videoId == video.videoId
            if !isPlaying, self.pendingSeek != nil || (sameVideo && self.isConcluded) {
                return
            }
            if isPlaying, sameVideo {
                self.reload()
                return
            }
        }
        let reconciledIntent = self.intent.reconciled(
            with: update,
            isPlaying: isPlaying,
            wasPlaying: self.isPlaying,
            isLoading: self.phase == .loading,
            isConcluded: self.isConcluded
        )
        self.assign(\.intent, reconciledIntent)
        self.applySnapshot(update, isPlaying: isPlaying)
        if self.isConcluded, isPlaying, !update.isAd, update.videoId == video.videoId {
            self.isConcluded = false
        }
        self.followDrift(update)
        self.reconcileMedia(update)
    }

    private func applySnapshot(_ update: YouTubePlaybackUpdate, isPlaying: Bool) {
        if isPlaying, !self.isPlaying {
            self.willStart?()
        }
        self.assign(\.isPlaying, isPlaying)
        self.assign(\.progress, update.progress)
        self.assign(\.duration, update.duration)
        self.assign(\.isShowingAd, update.isAd)
        self.updateLiveState(from: update)
        guard !update.isAd else { return }
        if isPlaying {
            self.options.refreshMediaIfNeeded()
        }
        if update.isPlaying, Self.showsLiveAmbient {
            self.options.refreshStoryboardIfNeeded()
        }
    }

    private func updateLiveState(from update: YouTubePlaybackUpdate) {
        guard update.isReadyContent(of: update.videoId) else { return }
        let isLive = update.isLive || self.video?.isLive == true
        self.assign(\.isLive, isLive)
        if isLive, update.videoId == self.video?.videoId, self.video?.isLive != true {
            self.video?.isLive = true
        }
    }

    private func assign<Value: Equatable>(
        _ keyPath: ReferenceWritableKeyPath<YouTubeVideoPlayback, Value>,
        _ value: Value
    ) {
        if self[keyPath: keyPath] != value {
            self[keyPath: keyPath] = value
        }
    }

    private static var showsLiveAmbient: Bool {
        AmbientVideoBackdrop.effectiveStyle(
            requestedStyle: SettingsManager.shared.resolvedAmbientStyle,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            lowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
        ) == .live
    }

    private func followDrift(_ update: YouTubePlaybackUpdate) {
        guard !update.isAd,
              let videoId = update.videoId,
              let current = self.video,
              videoId != current.videoId,
              !self.isConcluded || update.isReadyContent(of: videoId)
        else { return }
        self.logger.info("YouTubePlayer: page drifted to a different video, following")
        if let eventIssuedAt = update.eventIssuedAtMilliseconds {
            self.clock.observe(eventAt: eventIssuedAt)
        }
        let isReady = update.isReadyContent(of: videoId)
        let wasDeferred = self.phase == .deferred
        self.conclude()
        self.video = YouTubeVideo(
            videoId: videoId,
            title: update.title ?? current.title,
            channelName: current.channelName,
            channelId: current.channelId,
            isLive: isReady && update.isLive
        )
        self.resetVideoState(videoId)
        self.isLive = isReady && update.isLive
        self.contentProgress = isReady ? update.progress : 0
        self.watchActivity = UUID()
        self.isConcluded = false
        if wasDeferred {
            self.switchIdentity()
        } else if !isReady || update.hasMediaError {
            self.setPhase(.loading)
        }
    }

    private func reconcileMedia(_ update: YouTubePlaybackUpdate) {
        guard let videoId = self.video?.videoId else { return }
        let ownsMedia = update.isAd
            ? update.boundVideoId == videoId
            : update.videoId == videoId && update.boundVideoId == videoId
        if self.phase == .loading, update.hasReadyMedia, !update.hasMediaError, ownsMedia {
            self.setPhase(.live)
        }
        if update.hasMediaError, !update.isAd,
           update.boundVideoId == nil || update.boundVideoId == videoId,
           update.videoId == nil || update.videoId == videoId
        {
            self.deferReload()
        }
        if update.isReadyContent(of: videoId) {
            self.contentProgress = update.progress
        }
    }
}
