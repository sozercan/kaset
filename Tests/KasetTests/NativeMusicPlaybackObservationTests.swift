import Foundation
import Testing
@testable import Kaset

extension NativeMusicPlaybackTests {
    @Test("Repeated playback state updates skip unchanged writes while preserving transitions")
    func unchangedPlaybackStateUpdatesDoNotInvalidateObservers() async {
        defer { self.finish() }
        await self.player.play(song: TestFixtures.makeSong(id: "a", duration: 120))
        self.player.updatePlaybackState(isPlaying: true, progress: 10, duration: 120, observedVideoId: "a")
        let sequenceBefore = self.player.playbackStateObservationSequence

        let stateChanges = observeChanges { _ = self.player.state }
        let durationChanges = observeChanges { _ = self.player.duration }
        let videoIdChanges = observeChanges { _ = self.player.playbackStateVideoId }
        let progressChanges = observeChanges { _ = self.player.progress }

        for _ in 0 ..< 3 {
            self.player.updatePlaybackState(isPlaying: true, progress: 10, duration: 120, observedVideoId: "a")
        }
        #expect(stateChanges.isEmpty)
        #expect(durationChanges.isEmpty)
        #expect(videoIdChanges.isEmpty)
        #expect(progressChanges.isEmpty)
        #expect(self.player.playbackStateObservationSequence == sequenceBefore + 3)

        self.player.updatePlaybackState(isPlaying: true, progress: 11, duration: 120, observedVideoId: "a")
        #expect(progressChanges.count == 1)
        #expect(stateChanges.isEmpty)
        #expect(durationChanges.isEmpty)
        #expect(videoIdChanges.isEmpty)

        self.player.updatePlaybackState(isPlaying: false, progress: 11, duration: 120, observedVideoId: "a", isBuffering: true)
        #expect(stateChanges.count == 1)
        #expect(self.player.state == .buffering)

        let pauseChanges = observeChanges { _ = self.player.state }
        self.player.updatePlaybackState(isPlaying: false, progress: 11, duration: 180, observedVideoId: "a")
        #expect(pauseChanges.count == 1)
        #expect(self.player.state == .paused)
        #expect(durationChanges.count == 1)

        self.player.updatePlaybackState(isPlaying: false, progress: 11, duration: 180, observedVideoId: "b")
        #expect(videoIdChanges.count == 1)
    }

    @Test("Steady-state 4 Hz native playback advances progress without invalidating discrete properties")
    func steadyStateNativePlaybackDoesNotInvalidateDiscreteObservers() async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        await self.player.play(videoId: "a")
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying && self.player.progress > 0 && self.player.duration > 0 })

        let startProgress = self.player.progress
        let stateChanges = observeChanges { _ = self.player.state }
        let durationChanges = observeChanges { _ = self.player.duration }
        let adChanges = observeChanges { _ = self.player.isShowingAd }
        let videoIdChanges = observeChanges { _ = self.player.playbackStateVideoId }
        let progressChanges = observeChanges { _ = self.player.progress }

        try #require(await eventually(timeout: .seconds(5)) { self.player.progress >= startProgress + 0.6 })
        #expect(progressChanges.count == 1)
        #expect(stateChanges.isEmpty)
        #expect(durationChanges.isEmpty)
        #expect(adChanges.isEmpty)
        #expect(videoIdChanges.isEmpty)

        self.player.transport.pause()
        #expect(stateChanges.count == 1)
        #expect(self.player.state == .paused)
    }
}
