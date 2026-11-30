import Foundation
import Testing
@testable import Kaset

@Suite("Autoplay stall recovery", .serialized, .tags(.service))
@MainActor
struct AutoplayStallRecoveryTests {
    private func makeStalledPlayerService() -> PlayerService {
        let playerService = PlayerService()
        playerService.state = .loading
        playerService.shouldResumeAfterInterruption = true
        playerService.isAwaitingPlaybackConfirmation = true
        playerService.isExplicitPauseIntentActive = false
        playerService.pendingPlayVideoId = "stalled-video"
        return playerService
    }

    @Test("A load that never starts playing requests native playback")
    func stalledLoadRequestsNativePlayback() async {
        let playerService = self.makeStalledPlayerService()
        var playRequests = 0
        playerService.autoplayStallRecoveryPlayAction = { playRequests += 1 }

        playerService.scheduleAutoplayStallRecovery(delays: [.milliseconds(5), .milliseconds(5)])
        await playerService.autoplayStallRecoveryTask?.value

        #expect(playRequests == 2)
    }

    @Test("Confirmed playback cancels the pending recovery")
    func confirmedPlaybackCancelsRecovery() async {
        let playerService = self.makeStalledPlayerService()
        var playRequests = 0
        playerService.autoplayStallRecoveryPlayAction = { playRequests += 1 }

        playerService.scheduleAutoplayStallRecovery(delays: [.milliseconds(50)])
        let task = playerService.autoplayStallRecoveryTask
        playerService.confirmPlaybackStarted()
        await task?.value

        #expect(playRequests == 0)
        #expect(playerService.autoplayStallRecoveryTask == nil)
    }

    @Test("An explicit pause is never overridden")
    func explicitPauseIsRespected() async {
        let playerService = self.makeStalledPlayerService()
        var playRequests = 0
        playerService.autoplayStallRecoveryPlayAction = { playRequests += 1 }

        playerService.scheduleAutoplayStallRecovery(delays: [.milliseconds(20)])
        playerService.isExplicitPauseIntentActive = true
        playerService.state = .paused
        await playerService.autoplayStallRecoveryTask?.value

        #expect(playRequests == 0)
    }

    @Test("A newer track load stops recovery for the previous one")
    func newerLoadStopsStaleRecovery() async {
        let playerService = self.makeStalledPlayerService()
        var playRequests = 0
        playerService.autoplayStallRecoveryPlayAction = { playRequests += 1 }

        playerService.scheduleAutoplayStallRecovery(delays: [.milliseconds(20)])
        playerService.pendingPlayVideoId = "another-video"
        await playerService.autoplayStallRecoveryTask?.value

        #expect(playRequests == 0)
    }

    @Test("A pause reported before the track really starts is recovered")
    func earlyUnexpectedPauseRecovers() async {
        let playerService = self.makeStalledPlayerService()
        playerService.isAwaitingPlaybackConfirmation = false
        playerService.state = .paused
        playerService.progress = 0.4
        var playRequests = 0
        playerService.autoplayStallRecoveryPlayAction = { playRequests += 1 }

        playerService.scheduleAutoplayStallRecoveryAfterUnexpectedPause()
        let task = playerService.autoplayStallRecoveryTask
        #expect(task != nil)
        task?.cancel()
        playerService.scheduleAutoplayStallRecovery(delays: [.milliseconds(5)])
        await playerService.autoplayStallRecoveryTask?.value

        #expect(playRequests == 1)
        #expect(playerService.autoplayStallRecoveryTask == nil)
    }

    @Test("A pause in the middle of a song is left alone")
    func midSongPauseIsNotResumed() {
        let playerService = self.makeStalledPlayerService()
        playerService.isAwaitingPlaybackConfirmation = false
        playerService.state = .paused
        playerService.progress = 60

        playerService.scheduleAutoplayStallRecoveryAfterUnexpectedPause()

        #expect(playerService.autoplayStallRecoveryTask == nil)
    }

    @Test("Unexpected-pause recovery is bounded for one track")
    func unexpectedPauseRecoveryIsBounded() {
        let playerService = self.makeStalledPlayerService()
        playerService.state = .paused
        var scheduled = 0
        for _ in 0 ..< 5 {
            playerService.scheduleAutoplayStallRecoveryAfterUnexpectedPause()
            if playerService.autoplayStallRecoveryTask != nil {
                scheduled += 1
            }
            playerService.cancelAutoplayStallRecovery()
        }

        #expect(scheduled == PlayerService.autoplayStallUnexpectedPauseLimit)
    }

    @Test("Nothing is scheduled when playback is not awaiting confirmation")
    func idlePlayerSchedulesNothing() {
        let playerService = PlayerService()
        playerService.scheduleAutoplayStallRecovery(delays: [.milliseconds(5)])
        #expect(playerService.autoplayStallRecoveryTask == nil)
    }
}
