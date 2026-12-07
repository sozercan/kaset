import Foundation

struct SyncedLyricLineRange: Equatable {
    let startMs: Int
    let endMs: Int
}

struct SyncedLyricsBucket: Equatable {
    let lineIndex: Int?
    let bucket: Int
    let nextBoundaryMs: Int?

    static func at(_ timeMs: Int, in ranges: [SyncedLyricLineRange]) -> SyncedLyricsBucket {
        guard !ranges.isEmpty else {
            return SyncedLyricsBucket(lineIndex: nil, bucket: -1, nextBoundaryMs: nil)
        }
        for (index, range) in ranges.enumerated() {
            if timeMs >= range.startMs, timeMs < range.endMs {
                return SyncedLyricsBucket(
                    lineIndex: index,
                    bucket: index,
                    nextBoundaryMs: range.endMs == Int.max ? nil : range.endMs
                )
            }
            if timeMs < range.startMs {
                return SyncedLyricsBucket(lineIndex: nil, bucket: -(index + 1), nextBoundaryMs: range.startMs)
            }
        }
        return SyncedLyricsBucket(lineIndex: nil, bucket: -(ranges.count + 1), nextBoundaryMs: nil)
    }
}

struct SyncedLyricsPlaybackClock: Equatable {
    static let maximumExtrapolation: Duration = .milliseconds(1000)
    static let stalledMaximumExtrapolation: Duration = .zero
    static let stallDetectionInterval: Duration = .milliseconds(150)
    static let stallProgressToleranceMs: Double = 5
    static let maximumRate: Double = 16

    struct Anchor: Equatable {
        let positionMs: Double
        let isPlaying: Bool
        let rate: Double
        let videoId: String?
        let instant: ContinuousClock.Instant
        let isStalled: Bool

        var extrapolationLimit: Duration {
            self.isStalled
                ? SyncedLyricsPlaybackClock.stalledMaximumExtrapolation
                : SyncedLyricsPlaybackClock.maximumExtrapolation
        }

        var isAdvancing: Bool {
            self.isPlaying && self.rate > 0
        }
    }

    private(set) var anchor: Anchor?

    mutating func observe(
        progress: TimeInterval,
        isPlaying: Bool,
        rate: Double,
        videoId: String?,
        at instant: ContinuousClock.Instant
    ) {
        let positionMs = progress.isFinite ? max(0, progress * 1000) : 0
        let normalizedRate = rate.isFinite && rate >= 0 ? min(rate, Self.maximumRate) : 1
        var isStalled = false
        if isPlaying, let previous = self.anchor, previous.isPlaying, previous.videoId == videoId {
            let elapsed = instant - previous.instant
            let advanceMs = positionMs - previous.positionMs
            if abs(advanceMs) < Self.stallProgressToleranceMs {
                isStalled = previous.isStalled || elapsed >= Self.stallDetectionInterval
            }
        }
        self.anchor = Anchor(
            positionMs: positionMs,
            isPlaying: isPlaying,
            rate: normalizedRate,
            videoId: videoId,
            instant: instant,
            isStalled: isStalled
        )
    }

    mutating func seek(to progress: TimeInterval, at instant: ContinuousClock.Instant) {
        guard let anchor else { return }
        self.anchor = Anchor(
            positionMs: progress.isFinite ? max(0, progress * 1000) : 0,
            isPlaying: anchor.isPlaying,
            rate: anchor.rate,
            videoId: anchor.videoId,
            instant: instant,
            isStalled: false
        )
    }

    mutating func hold(at instant: ContinuousClock.Instant) {
        guard let anchor, anchor.isAdvancing, let positionMs = self.positionMs(at: instant) else { return }
        self.anchor = Anchor(
            positionMs: Double(positionMs),
            isPlaying: false,
            rate: anchor.rate,
            videoId: anchor.videoId,
            instant: instant,
            isStalled: false
        )
    }

    mutating func reset() {
        self.anchor = nil
    }

    func positionMs(at instant: ContinuousClock.Instant) -> Int? {
        guard let anchor else { return nil }
        guard anchor.isAdvancing else { return Int(anchor.positionMs.rounded(.down)) }
        let elapsed = min(max(instant - anchor.instant, .zero), anchor.extrapolationLimit)
        let position = anchor.positionMs + Self.milliseconds(elapsed) * anchor.rate
        return Int(position.rounded(.down))
    }

    func delayUntilPosition(_ targetMs: Int, from instant: ContinuousClock.Instant) -> Duration? {
        guard let anchor, anchor.isAdvancing else { return nil }
        let horizon = anchor.instant + anchor.extrapolationLimit
        guard instant < horizon else { return nil }
        let targetElapsedMs = ((Double(targetMs) - anchor.positionMs) / anchor.rate).rounded(.up)
        guard targetElapsedMs.isFinite,
              targetElapsedMs <= Self.milliseconds(anchor.extrapolationLimit)
        else { return nil }
        let targetInstant = anchor.instant + .milliseconds(Int64(max(0, targetElapsedMs)))
        return max(targetInstant - instant, .zero)
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15
    }
}

@MainActor
final class SyncedLyricsTimeline {
    struct Output: Equatable {
        let lineIndex: Int?
        let displayTimeMs: Int
    }

    static let maximumTickInterval: Duration = .milliseconds(1000)
    static let boundaryOvershoot: Duration = .milliseconds(1)

    var onOutput: (@MainActor (Output) -> Void)?

    private(set) var isActive = false
    private(set) var clock = SyncedLyricsPlaybackClock()
    private(set) var lineRanges: [SyncedLyricLineRange] = []
    private var lastBucket: Int?
    private var leaseHolders = 0
    private var tickTask: Task<Void, Never>?
    private var tickGeneration: UInt64 = 0
    private let now: @MainActor () -> ContinuousClock.Instant

    init(now: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        self.now = now
    }

    var isTickScheduled: Bool {
        self.tickTask != nil
    }

    func acquireLease() {
        self.leaseHolders += 1
    }

    func releaseLease() {
        self.leaseHolders = max(0, self.leaseHolders - 1)
        if self.leaseHolders == 0 {
            self.stop()
        }
    }

    func start(lineRanges: [SyncedLyricLineRange], trackVideoIds: Set<String> = []) {
        if !trackVideoIds.isEmpty,
           let anchorVideoId = self.clock.anchor?.videoId,
           !trackVideoIds.contains(anchorVideoId)
        {
            self.clock.reset()
        }
        self.isActive = true
        self.lineRanges = lineRanges
        self.lastBucket = nil
        self.refresh(force: true)
    }

    func stop() {
        self.isActive = false
        self.lastBucket = nil
        self.cancelTick()
    }

    func observePlayback(
        progress: TimeInterval,
        isPlaying: Bool,
        rate: Double,
        videoId: String?,
        at instant: ContinuousClock.Instant
    ) {
        self.clock.observe(
            progress: progress,
            isPlaying: isPlaying,
            rate: rate,
            videoId: videoId,
            at: instant
        )
        self.refresh(force: false)
    }

    func seek(to progress: TimeInterval) {
        self.clock.seek(to: progress, at: self.now())
        self.refresh(force: false)
    }

    func holdPosition(at instant: ContinuousClock.Instant) {
        self.clock.hold(at: instant)
        self.refresh(force: false)
    }

    func resetPlayback() {
        self.clock.reset()
        self.lastBucket = nil
        self.cancelTick()
    }

    func refresh(force: Bool) {
        guard self.isActive else {
            self.cancelTick()
            return
        }
        let instant = self.now()
        guard let positionMs = self.clock.positionMs(at: instant) else {
            self.cancelTick()
            return
        }
        let bucket = SyncedLyricsBucket.at(positionMs, in: self.lineRanges)
        if force || bucket.bucket != self.lastBucket {
            self.lastBucket = bucket.bucket
            self.onOutput?(Output(lineIndex: bucket.lineIndex, displayTimeMs: positionMs))
        }
        self.scheduleTick(after: bucket, at: instant)
    }

    private func scheduleTick(after bucket: SyncedLyricsBucket, at instant: ContinuousClock.Instant) {
        self.cancelTick()
        guard let nextBoundaryMs = bucket.nextBoundaryMs,
              let boundaryDelay = self.clock.delayUntilPosition(nextBoundaryMs, from: instant)
        else { return }
        let delay = min(boundaryDelay + Self.boundaryOvershoot, Self.maximumTickInterval)
        self.tickGeneration &+= 1
        let generation = self.tickGeneration
        self.tickTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay, tolerance: .milliseconds(2))
            guard let self, !Task.isCancelled, self.tickGeneration == generation else { return }
            self.tickTask = nil
            self.refresh(force: false)
        }
    }

    private func cancelTick() {
        self.tickGeneration &+= 1
        self.tickTask?.cancel()
        self.tickTask = nil
    }
}
