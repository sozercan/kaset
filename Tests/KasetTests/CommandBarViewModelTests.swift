import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .timeLimit(.minutes(1)))
@MainActor
struct CommandBarViewModelTests {
    @MainActor
    final class Recorder {
        let player = MockPlayerService()
        var routed: [String] = []
        var prewarms = 0
        var dismissals = 0
        var resolved: [String] = []
        var described = 0
        var cancelled = false
    }

    @available(macOS 26.0, *)
    typealias Resolve = @MainActor @Sendable (String) async throws -> CommandBarParseResult
    typealias Describe = @MainActor @Sendable () async throws -> String

    @Test("Local commands bypass Apple Intelligence and auto-dismiss")
    func localCommandsBypassAI() async {
        guard #available(macOS 26.0, *) else { return }
        let (viewModel, recorder) = self.make { _ in Self.parsed(.play) }

        viewModel.handleAppear()
        await self.submit("Skip this song", to: viewModel)

        #expect(recorder.prewarms == 1)
        #expect(recorder.resolved.isEmpty)
        #expect(recorder.player.nextCallCount == 1)
        #expect(viewModel.message == .result("Skipped"))
        #expect(recorder.dismissals == 1)
    }

    @Test("Single flight ignores overlapping submissions and stale cleanup")
    func singleFlight() async {
        guard #available(macOS 26.0, *) else { return }
        let first = AsyncGate()
        let second = AsyncGate()
        let (viewModel, recorder) = self.make(timeout: .seconds(5)) { command in
            await (command.contains("first") ? first : second).wait()
            return Self.parsed(.search, subject: command)
        }

        viewModel.inputText = "find first obscure request"
        viewModel.submit()
        viewModel.submit()
        await self.waitUntil { recorder.resolved.count == 1 }
        viewModel.cancelActiveRequest()
        viewModel.inputText = "find second obscure request"
        viewModel.submit()
        await self.waitUntil { recorder.resolved.count == 2 }
        await first.open()
        try? await Task.sleep(for: .milliseconds(30))
        viewModel.submit()

        #expect(viewModel.activity == .processing)
        #expect(recorder.resolved.count == 2)
        await second.open()
        await self.waitUntil { viewModel.activity == .idle }
        #expect(recorder.routed == ["second obscure request"])
    }

    @Test("A timeout falls back to local parsing without awaiting the model")
    func timeoutFallsBack() async {
        guard #available(macOS 26.0, *) else { return }
        let gate = AsyncGate()
        let (viewModel, recorder) = self.make { _ in
            await gate.wait()
            return Self.parsed(.play)
        }

        await self.submit("Search for Billie Eilish", to: viewModel)

        #expect(recorder.routed == ["Billie Eilish"])
        await gate.open()
    }

    @Test("Non-recoverable model errors are shown instead of guessed")
    func blockedContentShowsError() async {
        guard #available(macOS 26.0, *) else { return }
        let (viewModel, recorder) = self.make { _ in throw AIError.contentBlocked }

        await self.submit("play something odd", to: viewModel)

        #expect(viewModel.message == .error("I can't help with that request. Try rephrasing your request."))
        #expect(recorder.player.playQueueCallCount == 0)
    }

    @Test("Dismiss cancels an in-flight command or queue analysis", arguments: ["Play something chill", "What's in my queue?"])
    func dismissCancels(command: String) async {
        guard #available(macOS 26.0, *) else { return }
        let recorder = Recorder()
        let wait: Describe = {
            do {
                try await Task.sleep(for: .seconds(5))
            } catch {
                recorder.cancelled = true
            }
            return ""
        }
        let (viewModel, _) = self.make(recorder: recorder, timeout: .seconds(5), resolve: { _ in
            _ = try await wait()
            return Self.parsed(.play)
        }, describe: wait)

        viewModel.inputText = command
        viewModel.submit()
        try? await Task.sleep(for: .milliseconds(20))
        viewModel.dismiss()
        await self.waitUntil { recorder.cancelled }

        #expect(recorder.cancelled)
        #expect(recorder.dismissals == 1)
        #expect(viewModel.activity == .idle)
        #expect(viewModel.message == nil)
    }

    @Test("Queue inspection uses the model description, locally or from a parsed action", arguments: ["What's in my queue?", "give me a read on the queue"])
    func queueInspection(command: String) async {
        guard #available(macOS 26.0, *) else { return }
        let (viewModel, recorder) = self.make(resolve: { _ in Self.parsed(.inspectQueue) }, describe: { "Dreamy late-night run." })

        await self.submit(command, to: viewModel)

        #expect(recorder.described == 1)
        #expect(recorder.resolved.count == (command.hasPrefix("What") ? 0 : 1))
        #expect(recorder.player.clearQueueCallCount == 0)
        #expect(viewModel.message == .result("Dreamy late-night run."))
        #expect(recorder.dismissals == 0)
    }

    @Test("Queue inspection falls back to a local summary when Apple Intelligence is unavailable")
    func queueInspectionFallsBack() async {
        guard #available(macOS 26.0, *) else { return }
        let (viewModel, recorder) = self.make(resolve: { _ in Self.parsed(.play) }, describe: { throw AIError.notAvailable(reason: "test") })
        recorder.player.currentIndex = 1
        recorder.player.currentTrack = recorder.player.queue[1]
        recorder.player.state = .paused

        await self.submit("whats in my queue", to: viewModel)

        #expect(viewModel.message == .result(
            "Apple Intelligence wasn't available for a fuller queue analysis, so here's a quick summary: Currently on \"Pink + White\" by Frank Ocean. Up next: \"Night Drive\" by Chromatics."
        ))
    }

    @Test("A parsed clear-queue action clears the queue")
    func aiClearQueue() async {
        guard #available(macOS 26.0, *) else { return }
        let (viewModel, recorder) = self.make { _ in Self.parsed(.clearQueue) }

        await self.submit("please wipe the queue", to: viewModel)

        #expect(recorder.player.clearQueueCallCount == 1)
        #expect(viewModel.message == .result("Queue cleared"))
    }

    @available(macOS 26.0, *)
    private func make(
        recorder: Recorder = Recorder(),
        timeout: Duration = .milliseconds(50),
        resolve: @escaping Resolve,
        describe: @escaping Describe = { "" }
    ) -> (CommandBarViewModel, Recorder) {
        let player = recorder.player
        player.queue = ["Dreams|Fleetwood Mac", "Pink + White|Frank Ocean", "Night Drive|Chromatics"].map { entry in
            let parts = entry.split(separator: "|").map(String.init)
            return Song(id: parts[0], title: parts[0], artists: [Artist(id: parts[1], name: parts[1])], videoId: parts[0])
        }
        player.currentTrack = player.queue[0]
        player.state = .playing
        let client = CommandBarViewModel.AIClient(
            prewarm: { recorder.prewarms += 1 },
            resolveCommand: { command in
                recorder.resolved.append(command)
                return try await resolve(command)
            },
            describeQueue: { _, _, _, _ in
                recorder.described += 1
                return try await describe()
            }
        )
        let viewModel = CommandBarViewModel(
            executor: CommandExecutor(client: MockYTMusicClient(), playerService: player),
            aiClient: client,
            timing: .init(request: timeout, queueDescription: timeout, autoDismiss: .zero),
            searchRouter: { recorder.routed.append($0) },
            dismissAction: { recorder.dismissals += 1 }
        )
        return (viewModel, recorder)
    }

    @available(macOS 26.0, *)
    private func submit(_ command: String, to viewModel: CommandBarViewModel) async {
        viewModel.inputText = command
        viewModel.submit()
        await self.waitUntil { viewModel.activity == .idle }
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @available(macOS 26.0, *)
    private static func parsed(_ action: CommandBarParseResult.Action, subject: String = "") -> CommandBarParseResult {
        CommandBarParseResult(action: action, subject: subject, shuffleScope: "", artist: "", genre: "", mood: "", era: "", version: "", activity: "")
    }
}
