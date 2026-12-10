import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct SeekScrubTests {
    private let issuedAt = Date(timeIntervalSinceReferenceDate: 1000)

    @Test("Scrubbing clamps and drives the displayed time and fraction")
    func scrubbingDrivesDisplay() {
        #expect(SeekScrub.scrubbing(to: 1.4) == .scrubbing(1))
        #expect(SeekScrub.scrubbing(to: -0.2) == .scrubbing(0))
        let scrub = SeekScrub.scrubbing(to: 0.25)
        #expect(scrub.time(progress: 10, duration: 200) == 50)
        #expect(scrub.fraction(progress: 10, duration: 200) == 0.25)
        #expect(SeekScrub.idle.fraction(progress: 50, duration: 200) == 0.25)
        #expect(SeekScrub.idle.fraction(progress: 50, duration: 0) == 0)
    }

    @Test("Commit seeks to the scrubbed time and holds it while playback settles")
    func commitHoldsTarget() {
        var scrub = SeekScrub.scrubbing(to: 0.5)
        #expect(scrub.commit(duration: 120, now: self.issuedAt) == 60)
        #expect(scrub == .settling(60, since: self.issuedAt))
        #expect(scrub.time(progress: 3, duration: 120) == 60)

        var idle = SeekScrub.idle
        #expect(idle.commit(duration: 120) == nil)
        var noDuration = SeekScrub.scrubbing(to: 0.5)
        #expect(noDuration.commit(duration: 0) == nil)
        #expect(noDuration == .idle)
    }

    @Test("Settling clears only on a confirming tick after the minimum age")
    func settlingReconciles() {
        let settling = SeekScrub.settling(42, since: self.issuedAt)
        #expect(settling.reconciled(progress: 42, now: self.issuedAt.addingTimeInterval(0.1)) == settling)
        #expect(settling.reconciled(progress: 10, now: self.issuedAt.addingTimeInterval(1)) == settling)
        #expect(settling.reconciled(progress: 43, now: self.issuedAt.addingTimeInterval(1)) == .idle)
    }

    @Test("Settling gives up on an unconfirmed seek once the timeout elapses")
    func settlingTimesOut() {
        let settling = SeekScrub.settling(42, since: self.issuedAt)
        #expect(settling.reconciled(progress: 80, now: self.issuedAt.addingTimeInterval(SeekScrub.settleTimeout - 0.1)) == settling)
        #expect(settling.reconciled(progress: 80, now: self.issuedAt.addingTimeInterval(SeekScrub.settleTimeout + 0.01)) == .idle)
    }

    @Test("Playback clock formats finite times and guards invalid values")
    func playbackClock() {
        #expect(TimeInterval(65).playbackClock == "1:05")
        #expect(TimeInterval(3725).playbackClock == "1:02:05")
        #expect(TimeInterval(-4).playbackClock == "0:00")
        #expect(TimeInterval.nan.playbackClock == "0:00")
    }
}
