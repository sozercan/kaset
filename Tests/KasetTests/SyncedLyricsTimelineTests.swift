import Foundation
import Testing
@testable import Kaset

@MainActor
private final class ManualClock {
    var instant = ContinuousClock.now

    func advance(_ duration: Duration) {
        self.instant += duration
    }
}

@Suite("Synced lyrics timing", .serialized, .tags(.service))
@MainActor
struct SyncedLyricsTimelineTests {
    private static let ranges = [
        SyncedLyricLineRange(startMs: 0, endMs: 1000),
        SyncedLyricLineRange(startMs: 1000, endMs: 2000),
        SyncedLyricLineRange(startMs: 2500, endMs: 3000),
    ]

    @Test("Display buckets follow lines, gaps, and overlaps")
    func displayBucketFollowsCurrentLine() {
        let lyrics = SyncedLyrics(lines: [
            SyncedLyricLine(timeInMs: 0, duration: 1000, text: "A", words: nil),
            SyncedLyricLine(timeInMs: 1000, duration: 1000, text: "B", words: nil),
            SyncedLyricLine(timeInMs: 2000, duration: 1000, text: "C", words: nil),
        ], source: "Test")

        #expect(lyrics.displayBucket(at: -1) == -1)
        #expect(lyrics.displayBucket(at: 0) == 0)
        #expect(lyrics.displayBucket(at: 999) == 0)
        #expect(lyrics.displayBucket(at: 1000) == 1)
        #expect(lyrics.displayBucket(at: 2500) == 2)
        #expect(lyrics.displayBucket(at: 3000) == -4)
        #expect(lyrics.lineRanges[0] == SyncedLyricLineRange(startMs: 0, endMs: 1000))

        let zeroDuration = SyncedLyrics(lines: [
            SyncedLyricLine(timeInMs: 0, duration: 0, text: "A", words: nil),
            SyncedLyricLine(timeInMs: 1000, duration: 0, text: "B", words: nil),
        ], source: "Test")
        #expect(zeroDuration.lineRanges[0] == SyncedLyricLineRange(startMs: 0, endMs: 1000))
        #expect(zeroDuration.displayBucket(at: 500) == 0)
        #expect(zeroDuration.displayBucket(at: 1000) == 1)
        #expect(SyncedLyricsBucket.at(5000, in: zeroDuration.lineRanges).nextBoundaryMs == nil)

        let gapped = SyncedLyrics(lines: [
            SyncedLyricLine(timeInMs: 0, duration: 500, text: "A", words: nil),
            SyncedLyricLine(timeInMs: 1000, duration: 500, text: "B", words: nil),
        ], source: "Test")
        #expect(gapped.displayBucket(at: 750) == -2)
        #expect(SyncedLyricsBucket.at(750, in: gapped.lineRanges).nextBoundaryMs == 1000)
        #expect(gapped.displayBucket(at: 1750) == -3)

        let overlapping = SyncedLyrics(lines: [
            SyncedLyricLine(timeInMs: 0, duration: 3000, text: "A", words: nil),
            SyncedLyricLine(timeInMs: 2000, duration: 1000, text: "B", words: nil),
        ], source: "Test")
        #expect(overlapping.lineRanges[0] == SyncedLyricLineRange(startMs: 0, endMs: 2000))
        #expect(overlapping.displayBucket(at: 2500) == 1)
    }

    @Test("Position extrapolates from the anchor while playing")
    func extrapolatesWhilePlaying() {
        let start = ContinuousClock.now
        var clock = SyncedLyricsPlaybackClock()
        #expect(clock.positionMs(at: start) == nil)

        clock.observe(progress: 10, isPlaying: true, rate: 1, videoId: "a", at: start)

        #expect(clock.positionMs(at: start) == 10000)
        #expect(clock.positionMs(at: start + .milliseconds(400)) == 10400)
        #expect(clock.positionMs(at: start - .milliseconds(50)) == 10000)
    }

    @Test("Position holds while paused and resumes from the new anchor")
    func holdsWhilePaused() {
        let start = ContinuousClock.now
        var clock = SyncedLyricsPlaybackClock()
        clock.observe(progress: 10, isPlaying: true, rate: 1, videoId: "a", at: start)
        clock.observe(progress: 10.3, isPlaying: false, rate: 1, videoId: "a", at: start + .milliseconds(300))

        #expect(clock.positionMs(at: start + .seconds(5)) == 10300)
        #expect(clock.delayUntilPosition(11000, from: start + .seconds(5)) == nil)

        clock.observe(progress: 10.3, isPlaying: true, rate: 1, videoId: "a", at: start + .seconds(6))
        #expect(clock.anchor?.isStalled == false)
        #expect(clock.positionMs(at: start + .milliseconds(6200)) == 10500)
    }

    @Test("Extrapolation never runs more than one update interval past the last sample")
    func extrapolationIsCapped() {
        let start = ContinuousClock.now
        var clock = SyncedLyricsPlaybackClock()
        clock.observe(progress: 20, isPlaying: true, rate: 1, videoId: "a", at: start)

        #expect(clock.positionMs(at: start + .seconds(10)) == 21000)
        #expect(clock.delayUntilPosition(20900, from: start) == .milliseconds(900))
        #expect(clock.delayUntilPosition(21500, from: start) == nil)
    }

    @Test("A playing sample that stops advancing is treated as a stall")
    func stalledProgressLimitsExtrapolation() {
        let start = ContinuousClock.now
        var clock = SyncedLyricsPlaybackClock()
        clock.observe(progress: 30, isPlaying: true, rate: 1, videoId: "a", at: start)
        clock.observe(progress: 30, isPlaying: true, rate: 1, videoId: "a", at: start + .seconds(1))

        #expect(clock.anchor?.isStalled == true)
        #expect(clock.positionMs(at: start + .seconds(3)) == 30000)
        #expect(clock.delayUntilPosition(30100, from: start + .seconds(1)) == nil)

        for sample in 2 ... 4 {
            clock.observe(progress: 30, isPlaying: true, rate: 1, videoId: "a", at: start + .seconds(sample))
            #expect(clock.positionMs(at: start + .seconds(sample) + .milliseconds(200)) == 30000)
        }

        clock.observe(progress: 30.4, isPlaying: true, rate: 1, videoId: "a", at: start + .milliseconds(3400))
        #expect(clock.anchor?.isStalled == false)
        #expect(clock.positionMs(at: start + .milliseconds(3900)) == 30900)
    }

    @Test("Closely spaced samples during a stall keep the position held")
    func closelySpacedStalledSamplesStayStalled() {
        let start = ContinuousClock.now
        var clock = SyncedLyricsPlaybackClock()
        clock.observe(progress: 30, isPlaying: true, rate: 1, videoId: "a", at: start)
        clock.observe(progress: 30, isPlaying: true, rate: 1, videoId: "a", at: start + .milliseconds(1000))
        clock.observe(progress: 30, isPlaying: true, rate: 1, videoId: "a", at: start + .milliseconds(1100))

        #expect(clock.anchor?.isStalled == true)
        #expect(clock.positionMs(at: start + .milliseconds(1400)) == 30000)
        #expect(clock.delayUntilPosition(30100, from: start + .milliseconds(1100)) == nil)

        clock.observe(progress: 30.5, isPlaying: true, rate: 1, videoId: "a", at: start + .milliseconds(1600))
        #expect(clock.anchor?.isStalled == false)
    }

    @Test("Seeks and track changes re-anchor without being mistaken for stalls")
    func seeksAndTrackChangesReanchor() {
        let start = ContinuousClock.now
        var clock = SyncedLyricsPlaybackClock()
        clock.observe(progress: 50, isPlaying: true, rate: 1, videoId: "a", at: start)

        clock.observe(progress: 5, isPlaying: true, rate: 1, videoId: "a", at: start + .seconds(1))
        #expect(clock.anchor?.isStalled == false)
        #expect(clock.positionMs(at: start + .milliseconds(1500)) == 5500)

        clock.observe(progress: 5, isPlaying: true, rate: 1, videoId: "b", at: start + .seconds(2))
        #expect(clock.anchor?.isStalled == false)

        clock.seek(to: 90, at: start + .milliseconds(2100))
        #expect(clock.anchor?.videoId == "b")
        #expect(clock.positionMs(at: start + .milliseconds(2300)) == 90200)

        clock.hold(at: start + .milliseconds(2400))
        #expect(clock.anchor?.isPlaying == false)
        #expect(clock.positionMs(at: start + .seconds(30)) == 90300)

        clock.reset()
        #expect(clock.positionMs(at: start + .seconds(3)) == nil)
    }

    @Test("Playback rate scales extrapolation and boundary delays")
    func playbackRateScalesExtrapolation() {
        let start = ContinuousClock.now
        var clock = SyncedLyricsPlaybackClock()
        clock.observe(progress: 1, isPlaying: true, rate: 2, videoId: "a", at: start)

        #expect(clock.positionMs(at: start + .milliseconds(200)) == 1400)
        #expect(clock.delayUntilPosition(1600, from: start) == .milliseconds(300))

        clock.observe(progress: 2, isPlaying: true, rate: 0, videoId: "a", at: start + .seconds(1))
        #expect(clock.positionMs(at: start + .seconds(2)) == 2000)

        clock.observe(progress: .nan, isPlaying: true, rate: .infinity, videoId: "a", at: start + .seconds(3))
        #expect(clock.positionMs(at: start + .milliseconds(3100)) == 100)
    }

    @Test("The timeline publishes only when the line or gap changes")
    func timelinePublishesOnBucketChanges() {
        let manualClock = ManualClock()
        let timeline = SyncedLyricsTimeline(now: { manualClock.instant })
        var outputs: [SyncedLyricsTimeline.Output] = []
        timeline.onOutput = { outputs.append($0) }
        defer { timeline.stop() }

        timeline.observePlayback(progress: 0.2, isPlaying: false, rate: 1, videoId: "a", at: manualClock.instant)
        #expect(outputs.isEmpty)

        timeline.start(lineRanges: Self.ranges)
        #expect(outputs == [SyncedLyricsTimeline.Output(lineIndex: 0, displayTimeMs: 200)])

        timeline.observePlayback(progress: 0.6, isPlaying: false, rate: 1, videoId: "a", at: manualClock.instant)
        #expect(outputs.count == 1)

        timeline.observePlayback(progress: 2.1, isPlaying: false, rate: 1, videoId: "a", at: manualClock.instant)
        #expect(outputs.last == SyncedLyricsTimeline.Output(lineIndex: nil, displayTimeMs: 2100))

        timeline.seek(to: 1.5)
        #expect(outputs.last == SyncedLyricsTimeline.Output(lineIndex: 1, displayTimeMs: 1500))
        #expect(outputs.count == 3)

        timeline.start(lineRanges: Self.ranges)
        #expect(outputs.count == 4)
    }

    @Test("Starting another track's lyrics ignores the previous track's position")
    func startingNewTrackLyricsDropsStaleAnchor() {
        let manualClock = ManualClock()
        let timeline = SyncedLyricsTimeline(now: { manualClock.instant })
        var outputs: [SyncedLyricsTimeline.Output] = []
        timeline.onOutput = { outputs.append($0) }
        defer { timeline.stop() }

        timeline.observePlayback(progress: 1.5, isPlaying: true, rate: 1, videoId: "a", at: manualClock.instant)
        timeline.start(lineRanges: Self.ranges, trackVideoIds: ["b", "b-audio"])

        #expect(outputs.isEmpty)
        #expect(timeline.clock.anchor == nil)
        #expect(!timeline.isTickScheduled)

        timeline.observePlayback(progress: 0.2, isPlaying: true, rate: 1, videoId: "b-audio", at: manualClock.instant)
        #expect(outputs == [SyncedLyricsTimeline.Output(lineIndex: 0, displayTimeMs: 200)])

        timeline.start(lineRanges: Self.ranges, trackVideoIds: ["b", "b-audio"])
        #expect(timeline.clock.anchor?.videoId == "b-audio")
        #expect(outputs.last == SyncedLyricsTimeline.Output(lineIndex: 0, displayTimeMs: 200))
    }

    @Test("Ticks run only while lyrics are shown and playback advances")
    func ticksRunOnlyWhileActiveAndPlaying() {
        let manualClock = ManualClock()
        let timeline = SyncedLyricsTimeline(now: { manualClock.instant })
        var outputs: [SyncedLyricsTimeline.Output] = []
        timeline.onOutput = { outputs.append($0) }
        defer { timeline.stop() }

        timeline.observePlayback(progress: 0.5, isPlaying: true, rate: 1, videoId: "a", at: manualClock.instant)
        #expect(!timeline.isTickScheduled)
        #expect(outputs.isEmpty)

        timeline.start(lineRanges: Self.ranges)
        #expect(timeline.isTickScheduled)

        timeline.observePlayback(progress: 0.7, isPlaying: false, rate: 1, videoId: "a", at: manualClock.instant)
        #expect(!timeline.isTickScheduled)

        timeline.observePlayback(progress: 0.7, isPlaying: true, rate: 1, videoId: "a", at: manualClock.instant)
        #expect(timeline.isTickScheduled)

        timeline.stop()
        #expect(!timeline.isTickScheduled)
        timeline.observePlayback(progress: 1.5, isPlaying: true, rate: 1, videoId: "a", at: manualClock.instant)
        #expect(!timeline.isTickScheduled)
        #expect(outputs.count == 1)
    }

    @Test("Releasing the last lease stops the timeline")
    func lastLeaseReleaseStops() {
        let timeline = SyncedLyricsTimeline()
        timeline.acquireLease()
        timeline.acquireLease()
        timeline.start(lineRanges: Self.ranges)

        timeline.releaseLease()
        #expect(timeline.isActive)
        timeline.releaseLease()
        #expect(!timeline.isActive)
        timeline.releaseLease()
        #expect(!timeline.isActive)
    }

    @Test("A track reset clears the anchor so stale lines are not republished")
    func resetPlaybackClearsAnchor() {
        let manualClock = ManualClock()
        let timeline = SyncedLyricsTimeline(now: { manualClock.instant })
        var outputs: [SyncedLyricsTimeline.Output] = []
        timeline.onOutput = { outputs.append($0) }
        defer { timeline.stop() }

        timeline.start(lineRanges: Self.ranges)
        timeline.observePlayback(progress: 1.2, isPlaying: true, rate: 1, videoId: "a", at: manualClock.instant)
        #expect(outputs.count == 1)

        timeline.resetPlayback()
        #expect(timeline.clock.anchor == nil)
        #expect(!timeline.isTickScheduled)

        timeline.observePlayback(progress: 1.2, isPlaying: false, rate: 1, videoId: "b", at: manualClock.instant)
        #expect(outputs.count == 2)
        #expect(outputs.last?.lineIndex == 1)
    }

    @Test("A playing timeline advances to the next line on its own, close to the boundary")
    func playingTimelineAdvancesAtBoundary() async throws {
        let timeline = SyncedLyricsTimeline()
        var outputs: [(output: SyncedLyricsTimeline.Output, at: ContinuousClock.Instant)] = []
        timeline.onOutput = { outputs.append(($0, ContinuousClock.now)) }
        defer { timeline.stop() }

        let anchoredAt = ContinuousClock.now
        timeline.start(lineRanges: Self.ranges)
        timeline.observePlayback(progress: 0.85, isPlaying: true, rate: 1, videoId: "a", at: anchoredAt)
        #expect(outputs.last?.output.lineIndex == 0)

        let deadline = ContinuousClock.now + .seconds(3)
        while outputs.last?.output.lineIndex != 1, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }

        let advance = try #require(outputs.last)
        #expect(advance.output.lineIndex == 1)
        #expect(advance.output.displayTimeMs >= 1000)
        #expect(advance.at - anchoredAt >= .milliseconds(150))
    }
}
