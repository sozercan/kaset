import Foundation

struct ScrobbleThresholds {
    static let minimumTrackDuration: TimeInterval = 30

    let percent: Double
    let minSeconds: TimeInterval
    var allowsUnknownDuration = false

    func isMet(playTime: TimeInterval, duration: TimeInterval?) -> Bool {
        guard let duration, duration > 0 else {
            return self.allowsUnknownDuration && playTime >= self.minSeconds
        }
        guard duration >= Self.minimumTrackDuration else { return false }
        return playTime >= duration * self.percent || playTime >= self.minSeconds
    }
}

struct PlaybackHistory {
    enum Event {
        case played(from: TimeInterval, to: TimeInterval, at: Date)
        case jumped(from: TimeInterval, to: TimeInterval, at: Date)
    }

    struct Play {
        let start: Date
        var playTime: TimeInterval = 0
    }

    static let seekTolerance: TimeInterval = 5

    let startedAt: Date
    private(set) var events: [Event] = []
    private var lastProgress: TimeInterval
    private var playingSince: Date?

    init(startedAt: Date, progress: TimeInterval) {
        self.startedAt = startedAt
        self.lastProgress = progress
    }

    var hasPlayback: Bool {
        self.events.contains {
            if case .played = $0 {
                return true
            }
            return false
        }
    }

    mutating func record(progress: TimeInterval, isPlaying: Bool, at now: Date) {
        defer {
            self.lastProgress = progress
            self.playingSince = isPlaying ? now : nil
        }
        let delta = progress - self.lastProgress
        if isPlaying, let since = self.playingSince, delta > 0, delta < 2, now.timeIntervalSince(since) < 2 {
            self.appendPlayed(from: self.lastProgress, to: progress, at: now.addingTimeInterval(-delta))
        } else if abs(delta) > Self.seekTolerance {
            self.events.append(.jumped(from: self.lastProgress, to: progress, at: now))
        }
    }

    func plays(duration: TimeInterval?, thresholds: ScrobbleThresholds) -> [Play] {
        var plays = [Play(start: self.startedAt)]
        for event in self.events {
            switch event {
            case let .played(from, to, _):
                plays[plays.count - 1].playTime += to - from
            case let .jumped(from, to, at):
                let finished = plays[plays.count - 1].playTime
                if to < from - Self.seekTolerance, thresholds.isMet(playTime: finished, duration: duration) {
                    plays.append(Play(start: at))
                }
            }
        }
        return plays
    }

    private mutating func appendPlayed(from: TimeInterval, to: TimeInterval, at start: Date) {
        if case let .played(lastFrom, lastTo, lastStart) = self.events.last,
           abs(lastTo - from) < 0.001,
           abs(start.timeIntervalSince(lastStart.addingTimeInterval(lastTo - lastFrom))) < 2
        {
            self.events[self.events.count - 1] = .played(from: lastFrom, to: to, at: lastStart)
            return
        }
        self.events.append(.played(from: from, to: to, at: start))
    }
}
