import Foundation

struct PlayReport {
    struct Flush: Equatable {
        let from: Double
        let to: Double
        let elapsed: Int
        let final: Bool
    }

    let schedule: [Int]
    let interval: Int
    let send: @MainActor (Flush) async -> Void
}

@MainActor
final class NativePlayReports {
    var begin: NativePlayReporter.Begin = { _ in nil }
    private var play: UUID?
    private var loadToken: String?
    private var isOpen = false

    func start(_ play: UUID, for load: MusicWebLoad, tick: Duration, sample: @escaping NativePlayReporter.Sample) {
        guard self.play != play || (!self.isOpen && self.loadToken != load.token) else { return }
        self.play = play
        self.loadToken = load.token
        self.isOpen = true
        Task { [begin = self.begin] in
            await NativePlayReporter.run(load.videoId, tick: tick, begin: { videoID in
                let report = await begin(videoID)
                if report == nil, self.play == play {
                    self.isOpen = false
                }
                return report
            }, sample: sample)
        }
    }
}

@MainActor
struct NativePlayReporter {
    typealias Begin = @MainActor (String) async -> PlayReport?
    typealias Sample = @MainActor () -> Double?

    private var from: Double
    private var at: Double
    private var elapsed = 0.0
    private var due: Int
    private var later: ArraySlice<Int>
    private let interval: Int

    init(start: Double, at: Double, elapsed: Double = 0, schedule: [Int], interval: Int) {
        self.from = start
        self.at = at
        self.elapsed = elapsed
        self.later = schedule.dropFirst()
        self.due = schedule.first ?? interval
        self.interval = interval
    }

    static func run(_ videoID: String, tick: Duration, begin: Begin, sample: Sample) async {
        let began = ContinuousClock.now
        guard let start = sample(), let report = await begin(videoID) else { return }
        let now = sample() ?? start
        let setup = ContinuousClock.now - began
        let played = (0 ... setup / .seconds(1) + 1).contains(now - start)
        var reporter = NativePlayReporter(
            start: played ? start : now, at: now, elapsed: played ? setup / tick : 0, schedule: report.schedule, interval: report.interval
        )
        var sampled = ContinuousClock.now
        var sending: Task<Void, Never>?
        while !Task.isCancelled {
            try? await Task.sleep(for: tick)
            let progress = sample()
            let gap = max(1, (ContinuousClock.now - sampled) / tick)
            sampled = .now
            if let flush = reporter.advance(to: progress, after: gap) {
                sending = Task { [sending] in
                    await sending?.value
                    await report.send(flush)
                }
            }
            guard progress != nil else { break }
        }
        await sending?.value
    }

    mutating func advance(to position: Double?, after gap: Double = 1) -> PlayReport.Flush? {
        self.elapsed += gap
        if let position {
            if position < self.at || position > self.at + max(5, gap + 4) {
                defer { (self.from, self.at) = (position, position) }
                return self.at > self.from ? PlayReport.Flush(from: self.from, to: self.at, elapsed: Int(self.elapsed), final: false) : nil
            }
            self.at = position
            guard self.elapsed >= Double(self.due) else { return nil }
            self.due = self.later.popFirst() ?? self.due + self.interval
        }
        guard position == nil || self.at > self.from else { return nil }
        defer { self.from = self.at }
        return PlayReport.Flush(from: self.from, to: self.at, elapsed: Int(self.elapsed), final: position == nil)
    }
}
