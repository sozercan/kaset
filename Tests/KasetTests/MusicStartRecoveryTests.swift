import Foundation
import Testing
@testable import Kaset

@Suite("Music start recovery", .serialized, .tags(.service))
@MainActor
struct MusicStartRecoveryTests {
    private let harness = PlayerHarness()

    private var player: PlayerService {
        self.harness.player
    }

    private func startConfirmed(_ ids: String...) async {
        await self.player.playQueue(ids.map { TestFixtures.makeSong(id: $0, duration: 200) }, startingAt: 0)
        self.harness.confirm()
    }

    private var playCalls: Int {
        self.harness.web.calls.count(where: { $0 == .play })
    }

    private func startStalled(retries: Int) async {
        self.player.webSync.startRecovery.delays = Array(repeating: .milliseconds(10), count: retries)
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        self.harness.web.reset()
        self.harness.confirm(playing: false)
    }

    @Test("A track that loads but does not start gets bounded native play retries until it plays")
    func stalledStartRetriesNativePlay() async {
        defer { self.harness.tearDown() }
        await self.startStalled(retries: 3)
        #expect(self.playCalls == 1)
        #expect(await eventually { self.playCalls == 4 && !self.player.webSync.startRecovery.isRetryScheduled })
        #expect(self.playCalls == 4)
    }

    @Test("Start recovery stops once the track plays")
    func stalledStartStopsWhenPlaying() async {
        defer { self.harness.tearDown() }
        await self.startStalled(retries: 3)
        self.harness.confirm(playing: true, progress: 0.2)

        #expect(await eventually { !self.player.webSync.startRecovery.isRetryScheduled })
        #expect(self.playCalls == 1)
        #expect(self.player.state == .playing)
    }

    @Test("A track that starts and then stalls within its first seconds keeps its full retry budget")
    func startRecoveryKeepsBudgetAfterBriefPlayback() async {
        defer { self.harness.tearDown() }
        await self.startStalled(retries: 2)
        self.harness.confirm(playing: true, progress: 0.1)
        #expect(await eventually { !self.player.webSync.startRecovery.isRetryScheduled })
        #expect(self.playCalls == 1)

        self.harness.confirm(playing: false, progress: 0.3)
        #expect(self.player.webSync.startRecovery.isRetryScheduled)
        #expect(await eventually { self.playCalls == 3 && !self.player.webSync.startRecovery.isRetryScheduled })
        #expect(self.playCalls == 3)
    }

    @Test("Seeking back into the first seconds after the track has played does not reopen start recovery")
    func startRecoveryRetiresAfterStartWindow() async {
        defer { self.harness.tearDown() }
        self.player.webSync.startRecovery.delays = [.milliseconds(10)]
        await self.startConfirmed("a", "b")
        self.harness.confirm(progress: 4)
        self.harness.web.reset()

        self.harness.confirm(playing: false, progress: 1)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(!self.player.webSync.startRecovery.isStalled)
        self.player.webSync.startRecovery.resumeIfStalled()
        #expect(self.playCalls == 0)
    }

    @Test("A stalled restore recovers relative to its start position, including after a pending seek")
    func restoredStartRecoversAtPosition() async {
        defer { self.harness.tearDown() }
        self.player.webSync.startRecovery.delays = [.milliseconds(10)]
        await self.startConfirmed("a")
        self.player.transport.reload(at: 120, playing: true)
        await self.player.seek(to: 150)
        self.harness.web.reset()

        self.harness.confirm(playing: false, progress: 150.5)
        #expect(self.playCalls == 1)
        #expect(self.player.webSync.startRecovery.isRetryScheduled)
        #expect(await eventually { self.playCalls == 2 })
    }

    @Test("A user seek after a restored start retires start recovery")
    func userSeekRetiresStartRecovery() async {
        defer { self.harness.tearDown() }
        self.player.webSync.startRecovery.delays = [.milliseconds(10)]
        await self.startConfirmed("a", "b")
        self.player.transport.reload(at: 120, playing: true)
        self.harness.confirm(progress: 120.5)
        await self.player.seek(to: 30)
        self.harness.confirm(progress: 60)
        self.harness.web.reset()

        self.harness.confirm(playing: false, progress: 60)
        try? await Task.sleep(for: .milliseconds(30))
        self.player.webSync.startRecovery.resumeIfStalled()
        #expect(self.playCalls == 0)
    }

    @Test("A pause right after the start is recovered, but a mid-track pause and a user pause are not")
    func startRecoveryRespectsPauses() async {
        defer { self.harness.tearDown() }
        self.player.webSync.startRecovery.delays = [.milliseconds(10), .milliseconds(10)]
        await self.startConfirmed("a", "b", "c")
        self.harness.confirm(progress: 50)
        self.harness.web.reset()
        self.harness.confirm(playing: false, progress: 50)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(self.playCalls == 0)

        await self.player.next()
        self.harness.confirm(progress: 0.1)
        self.harness.web.reset()
        self.harness.confirm(playing: false, progress: 0.4)
        #expect(await eventually { self.playCalls == 2 })

        await self.player.next()
        self.harness.confirm(playing: false)
        await self.player.pause()
        self.harness.web.reset()
        self.harness.confirm(playing: false)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(self.playCalls == 0)
        #expect(!self.player.webSync.startRecovery.isStalled)
    }

    @Test("Activating the app resumes a track that never started")
    func activationResumesStalledStart() async {
        defer { self.harness.tearDown() }
        await self.startStalled(retries: 0)
        #expect(self.player.webSync.startRecovery.isStalled)
        self.harness.web.reset()

        self.player.webSync.startRecovery.resumeIfStalled()
        #expect(self.harness.web.calls == [.play])

        self.harness.confirm(progress: 0.3)
        self.harness.web.reset()
        self.player.webSync.startRecovery.resumeIfStalled()
        #expect(self.harness.web.calls.isEmpty)
    }
}
