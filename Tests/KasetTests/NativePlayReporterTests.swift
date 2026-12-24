import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.service))
@MainActor
struct NativePlayReporterTests {
    @Test("Listening time follows the server schedule, restarts after a seek and closes when the track is left")
    func schedule() {
        var reporter = NativePlayReporter(start: 0, at: 0, schedule: [2, 4], interval: 3)
        let positions: [Double?] = [1, 2, 3, 4, 50, 51, 52, nil]
        let flushes = positions.compactMap { reporter.advance(to: $0) }
        #expect(flushes == [
            PlayReport.Flush(from: 0, to: 2, elapsed: 2, final: false), PlayReport.Flush(from: 2, to: 4, elapsed: 4, final: false),
            PlayReport.Flush(from: 50, to: 52, elapsed: 7, final: false), PlayReport.Flush(from: 52, to: 52, elapsed: 8, final: true),
        ])
        var paused = NativePlayReporter(start: 5, at: 5, schedule: [], interval: 1)
        #expect(paused.advance(to: 5) == nil)
        var slowStart = NativePlayReporter(start: 0, at: 8, schedule: [10], interval: 10)
        #expect(slowStart.advance(to: 9) == nil)
        #expect(slowStart.advance(to: 60) == PlayReport.Flush(from: 0, to: 9, elapsed: 2, final: false))
        #expect(slowStart.advance(to: nil) == PlayReport.Flush(from: 60, to: 60, elapsed: 3, final: true))
        var slowSetup = NativePlayReporter(start: 0, at: 8, elapsed: 8, schedule: [10], interval: 10)
        #expect(slowSetup.advance(to: 9) == nil)
        #expect(slowSetup.advance(to: 10) == PlayReport.Flush(from: 0, to: 10, elapsed: 10, final: false))
        var slowRequest = NativePlayReporter(start: 0, at: 10, schedule: [1], interval: 1)
        #expect(slowRequest.advance(to: 17, after: 7) == PlayReport.Flush(from: 0, to: 17, elapsed: 7, final: false))
    }

    @Test("A seek while the report is being opened is not counted as listening")
    func seekDuringSetup() async {
        var positions: [Double?] = [2, 90, 91, nil]
        var flushes: [PlayReport.Flush] = []
        await NativePlayReporter.run("a", tick: .milliseconds(1), begin: { _ in
            PlayReport(schedule: [1], interval: 1) { flushes.append($0) }
        }, sample: { positions.isEmpty ? nil : positions.removeFirst() })
        #expect(flushes.first.map { [$0.from, $0.to] } == [90, 91])
    }

    @Test("Listening keeps counting, in order and up to where the track is left, while a report is slow")
    func slowReport() async {
        let left = ContinuousClock.now + .milliseconds(150)
        var position = 0.0
        var flushes: [PlayReport.Flush] = []
        await NativePlayReporter.run("a", tick: .milliseconds(5), begin: { _ in
            PlayReport(schedule: [1], interval: 1) {
                flushes.append($0)
                try? await Task.sleep(for: .milliseconds(flushes.count == 1 ? 300 : 0))
            }
        }, sample: {
            position += 1
            return ContinuousClock.now < left ? position : nil
        })
        #expect(zip(flushes, flushes.dropFirst()).allSatisfy { $0.to == $1.from })
        #expect(flushes.last.map { $0.final && $0.to >= 5 } == true)
    }

    @Test("A heard track is reported until it is left")
    func heard() async {
        var position = 0.0
        var flushes: [PlayReport.Flush] = []
        await NativePlayReporter.run("a", tick: .milliseconds(1), begin: { _ in
            PlayReport(schedule: [1], interval: 1) { flushes.append($0) }
        }, sample: {
            position += 1
            return position < 5 ? position : nil
        })
        #expect(flushes.last?.final == true)
        #expect(flushes.dropLast().allSatisfy { !$0.final && $0.to > $0.from })
        #expect(flushes.count > 1)
    }

    @Test("A play is reported once across reloads, and again only if its report could not be opened", arguments: [true, false])
    func reportAcrossReloads(opens: Bool) async {
        let reports = NativePlayReports()
        var begun = 0
        var closed = 0
        reports.begin = { _ in
            begun += 1
            return opens ? PlayReport(schedule: [1], interval: 1) { closed += $0.final ? 1 : 0 } : nil
        }
        let play = UUID()
        let loads = (0 ..< 2).map { _ in MusicWebLoad(videoId: "a", startAt: 0, wantsPlayback: true, route: .native(low: false)) }
        for load in [loads[0], loads[0], loads[1]] {
            var remaining = 3
            reports.start(play, for: load, tick: .milliseconds(1)) {
                remaining -= 1
                return remaining > 0 ? 1 : nil
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(begun == (opens ? 1 : 2))
        #expect(closed == (opens ? 1 : 0))
    }

    @Test("A report waits while WebKit plays part of the track and continues when native audio returns")
    func reportAcrossWebPlayback() async throws {
        let harness = PlayerHarness()
        let player = harness.player
        let url = try TestFixtures.makeSilentAudio(seconds: 30)
        defer { harness.tearDown(removing: url) }
        var begun = 0
        var flushes: [PlayReport.Flush] = []
        player.volume = 0
        player.transport.nativeQuality = { .auto }
        player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        player.transport.playReports.begin = { _ in
            begun += 1
            return PlayReport(schedule: [1], interval: 1) { flushes.append($0) }
        }
        await player.play(videoId: "a")
        try #require(await eventually(timeout: .seconds(6)) { !flushes.isEmpty })

        player.transport.fallbackToWeb(.airPlay)
        harness.confirm(progress: 20, duration: 30)
        try await Task.sleep(for: .milliseconds(1500))
        #expect(flushes.allSatisfy { !$0.final && $0.to < 15 })

        player.transport.reload(at: 20, playing: true)
        #expect(await eventually(timeout: .seconds(6)) { flushes.contains { $0.from >= 19 && $0.to > $0.from } })
        #expect(begun == 1)
        player.transport.stop()
        #expect(await eventually(timeout: .seconds(3)) { flushes.count(where: \.final) == 1 })
    }
}
