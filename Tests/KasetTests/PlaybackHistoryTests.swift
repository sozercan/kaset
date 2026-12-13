import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct PlaybackHistoryTests {
    private static let origin = Date(timeIntervalSince1970: 1_700_000_000)
    private static let thresholds = ScrobbleThresholds(percent: 0.5, minSeconds: 240, allowsUnknownDuration: true)

    @Test(
        "Threshold uses half the duration or the minimum seconds",
        arguments: [
            (playTime: 100.0, duration: 200.0, met: true),
            (playTime: 99.0, duration: 200.0, met: false),
            (playTime: 240.0, duration: 3600.0, met: true),
            (playTime: 29.0, duration: 29.0, met: false),
        ]
    )
    func threshold(playTime: TimeInterval, duration: TimeInterval, met: Bool) {
        #expect(Self.thresholds.isMet(playTime: playTime, duration: duration) == met)
    }

    @Test("Unknown durations only qualify when allowed")
    func unknownDuration() {
        #expect(Self.thresholds.isMet(playTime: 240, duration: nil))
        #expect(!ScrobbleThresholds(percent: 0.5, minSeconds: 240).isMet(playTime: 1000, duration: nil))
    }

    @Test("Counts only contiguous playing time and starts a new play on replay")
    func plays() {
        var history = Self.history([0 ... 120, 0 ... 50])
        history.record(progress: 52, isPlaying: true, at: Self.origin.addingTimeInterval(500))
        let plays = history.plays(duration: 200, thresholds: Self.thresholds)
        #expect(plays.map(\.playTime) == [120, 50])
        #expect(plays.map(\.start) == [Self.origin, Self.origin.addingTimeInterval(121)])
        #expect(history.hasPlayback)
    }

    @Test("Mix entries are credited separately with their own start times")
    func entryCredits() {
        let credits = Self.credits([0 ... 900], ends: [600, 1200, nil])
        #expect(credits.map { $0.scrobbled.map(\.start) } == [[Self.origin], [Self.origin.addingTimeInterval(600)], []])
        #expect(credits.map { $0.scrobbled.map(\.playTime) } == [[600], [300], []])
    }

    @Test("Seeking inside an unscrobbled entry restarts its credit")
    func seekResetsCredit() {
        #expect(Self.credits([0 ... 200, 300 ... 400], ends: [600, 1200, nil])[0].scrobbled.isEmpty)
        let credited = Self.credits([0 ... 200, 300 ... 550], ends: [600, 1200, nil])[0].scrobbled
        #expect(credited.map(\.start) == [Self.origin.addingTimeInterval(201)])
    }

    @Test("Seeking within a scrobbled entry does not rescrobble; rewinding to its start does")
    func replay() {
        let skipped = Self.credits([0 ... 300, 400 ... 590], ends: [600, 1200, nil])[0]
        #expect(skipped.scrobbled.count == 1)
        #expect(skipped.replayCount == 0)
        let replayed = Self.credits([0 ... 300, 2 ... 300], ends: [600, 1200, nil])[0]
        #expect(replayed.scrobbled.count == 2)
        #expect(replayed.replayCount == 1)
    }

    @Test("The final entry without an end time uses the minimum seconds")
    func unknownFinalEntry() {
        let credits = Self.credits([1200 ... 1440], ends: [600, 1200, nil])
        #expect(credits[2].scrobbled.map(\.playTime) == [240])
    }

    private static func history(_ segments: [ClosedRange<Int>]) -> PlaybackHistory {
        var history = PlaybackHistory(startedAt: self.origin, progress: TimeInterval(segments.first?.lowerBound ?? 0))
        var now = self.origin
        for segment in segments {
            for progress in segment {
                history.record(progress: TimeInterval(progress), isPlaying: true, at: now)
                now += 1
            }
        }
        return history
    }

    private static func credits(_ segments: [ClosedRange<Int>], ends: [TimeInterval?]) -> [MixCredits] {
        let entries = ends.enumerated().map { index, end in
            MixTrackEntry(startTime: TimeInterval(index) * 600, endTime: end, title: "\(index)", artist: "Artist")
        }
        let tracklist = MixTracklist(videoId: "v", entries: entries, source: .chapters)
        return MixCredits.all(in: tracklist, history: self.history(segments), videoDuration: nil, thresholds: self.thresholds)
    }
}
