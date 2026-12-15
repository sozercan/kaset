import Foundation

struct MixCredits {
    struct Credit {
        let start: Date
        var playTime: TimeInterval = 0
        var isScrobbled = false
    }

    let entry: MixTrackEntry
    let duration: TimeInterval?
    private(set) var credits: [Credit] = []
    private(set) var current: Credit?
    private let end: TimeInterval?
    private let isFinal: Bool
    private let thresholds: ScrobbleThresholds
    private var lastOverlapEnd: TimeInterval?
    private var completedScrobbledPlay = false

    static func all(
        in tracklist: MixTracklist,
        history: PlaybackHistory,
        videoDuration: TimeInterval?,
        thresholds: ScrobbleThresholds
    ) -> [MixCredits] {
        tracklist.entries.enumerated().map { index, entry in
            let next = tracklist.entries.indices.contains(index + 1) ? tracklist.entries[index + 1] : nil
            let isFinal = next == nil
            var walker = MixCredits(
                entry: entry,
                duration: tracklist.effectiveDuration(for: entry, videoDuration: videoDuration),
                end: entry.endTime ?? next?.startTime ?? (isFinal ? videoDuration : nil),
                isFinal: isFinal,
                thresholds: thresholds
            )
            for event in history.events {
                walker.apply(event)
            }
            return walker
        }
    }

    private init(
        entry: MixTrackEntry,
        duration: TimeInterval?,
        end: TimeInterval?,
        isFinal: Bool,
        thresholds: ScrobbleThresholds
    ) {
        self.entry = entry
        self.duration = duration
        self.end = end
        self.isFinal = isFinal
        self.thresholds = thresholds
    }

    var scrobbled: [Credit] {
        (self.credits + (self.current.map { [$0] } ?? [])).filter(\.isScrobbled)
    }

    var replayCount: Int {
        let all = self.credits + (self.current.map { [$0] } ?? [])
        return zip(all, all.dropFirst()).count { previous, _ in previous.isScrobbled }
    }

    private mutating func apply(_ event: PlaybackHistory.Event) {
        switch event {
        case let .jumped(_, to, _):
            self.close()
            self.lastOverlapEnd = to
        case let .played(from, to, at):
            self.play(from: from, to: to, at: at)
        }
    }

    private mutating func close() {
        guard let current else { return }
        self.credits.append(current)
        self.completedScrobbledPlay = self.completedScrobbledPlay || current.isScrobbled
        self.current = nil
    }

    private mutating func play(from: TimeInterval, to: TimeInterval, at: Date) {
        guard let entryEnd = self.end ?? (self.isFinal ? to : nil), entryEnd > self.entry.startTime else { return }
        let overlapStart = max(from, self.entry.startTime)
        let overlapEnd = min(to, entryEnd)
        guard overlapEnd > overlapStart else {
            if self.current != nil {
                self.close()
                self.lastOverlapEnd = nil
            }
            return
        }
        defer { self.lastOverlapEnd = overlapEnd }
        guard self.continueCredit(at: overlapStart) else { return }
        var credit = self.current ?? Credit(start: at.addingTimeInterval(overlapStart - from))
        credit.playTime += overlapEnd - overlapStart
        credit.isScrobbled = self.thresholds.isMet(playTime: credit.playTime, duration: self.duration)
        self.current = credit
    }

    private mutating func continueCredit(at overlapStart: TimeInterval) -> Bool {
        let nearStart = overlapStart <= self.entry.startTime + PlaybackHistory.seekTolerance
        let jump = self.lastOverlapEnd.map { overlapStart - $0 } ?? 0
        if let current, abs(jump) > PlaybackHistory.seekTolerance {
            if current.isScrobbled, jump < 0, nearStart {
                self.credits.append(current)
                self.current = nil
            } else if current.isScrobbled {
                return false
            } else {
                self.current = nil
            }
        }
        guard self.current == nil, self.completedScrobbledPlay else { return true }
        guard nearStart else { return false }
        self.completedScrobbledPlay = false
        return true
    }
}
