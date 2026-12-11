import Foundation
import Observation

@available(macOS 26.0, *)
@MainActor
@Observable
final class CommandBarViewModel {
    enum Activity: Equatable {
        case idle
        case processing
        case dismissing
    }

    enum Message: Equatable {
        case result(String)
        case error(String)
    }

    struct Timing {
        var request: Duration = .seconds(12)
        var queueDescription: Duration = .seconds(18)
        var autoDismiss: Duration = .seconds(1)
    }

    struct AIClient {
        typealias QueueDescriber = @MainActor @Sendable (
            _ queue: [Song],
            _ currentIndex: Int?,
            _ isPlaying: Bool,
            _ onPartial: @escaping @MainActor (String) -> Void
        ) async throws -> String

        let prewarm: @MainActor @Sendable () -> Void
        let resolveCommand: @MainActor @Sendable (_ command: String) async throws -> CommandBarParseResult
        let describeQueue: QueueDescriber

        @MainActor static var live: Self {
            let service = FoundationModelsService.shared
            return Self(
                prewarm: {
                    service.refreshAvailability()
                    service.prewarm(promptPrefix: CommandBarPrompts.commandBarInstructions())
                    service.prewarm(promptPrefix: CommandBarPrompts.queueDescriptionInstructions())
                },
                resolveCommand: { try await service.resolveCommand($0) },
                describeQueue: { try await service.describeQueue($0, currentIndex: $1, isPlaying: $2, onPartial: $3) }
            )
        }
    }

    var inputText = ""
    private(set) var activity = Activity.idle
    private(set) var message: Message?

    @ObservationIgnored private var requestTask: Task<Void, Never>?
    @ObservationIgnored private let executor: CommandExecutor
    @ObservationIgnored private let aiClient: AIClient
    @ObservationIgnored private let timing: Timing
    @ObservationIgnored private let searchRouter: @MainActor (String) async -> Void
    @ObservationIgnored private let dismissAction: @MainActor () -> Void

    init(
        executor: CommandExecutor,
        aiClient: AIClient = .live,
        timing: Timing = Timing(),
        searchRouter: @escaping @MainActor (String) async -> Void,
        dismissAction: @escaping @MainActor () -> Void
    ) {
        self.executor = executor
        self.aiClient = aiClient
        self.timing = timing
        self.searchRouter = searchRouter
        self.dismissAction = dismissAction
    }

    func handleAppear() {
        self.aiClient.prewarm()
    }

    func submit() {
        let command = self.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, self.activity == .idle else { return }
        self.activity = .processing
        self.message = nil
        let reservation = self.executor.playerService.reserveMusicPlaybackIntent()
        self.requestTask = Task {
            await self.process(command, reservation: reservation)
            if !Task.isCancelled {
                self.finish()
            }
        }
    }

    func executeSuggestion(_ command: String) {
        guard self.activity == .idle else { return }
        self.inputText = command
        self.submit()
    }

    func dismiss() {
        self.cancelActiveRequest()
        self.dismissAction()
    }

    func cancelActiveRequest() {
        self.requestTask?.cancel()
        self.finish()
    }

    private func finish() {
        self.requestTask = nil
        self.activity = .idle
    }

    private func process(_ command: String, reservation: MusicPlaybackReservation) async {
        guard let intent = await self.intent(for: command) else { return }
        if intent == .inspectQueue {
            await self.describeQueue()
        } else {
            await self.apply(self.executor.execute(intent, reservation: reservation))
        }
    }

    private func intent(for command: String) async -> MusicIntent? {
        if let intent = CommandIntentParser.localIntent(for: command) {
            return intent
        }
        do {
            let resolve = self.aiClient.resolveCommand
            return try await self.withTimeout(self.timing.request) { try await resolve(command) }.intent(for: command)
        } catch {
            switch AIError(error) {
            case .cancelled:
                return nil
            case let error where error.isFallbackEligible:
                DiagnosticsLogger.ai.info("Command bar falling back to local parsing: \(error.localizedDescription)")
                return CommandIntentParser.fallbackIntent(for: command)
            case let error:
                self.message = error.userMessage.map(Message.error)
                return nil
            }
        }
    }

    private func describeQueue() async {
        let player = self.executor.playerService
        guard !player.queue.isEmpty else {
            await self.apply(.info(self.executor.queueSummary()))
            return
        }
        let describe = self.aiClient.describeQueue
        let (queue, index, isPlaying) = (player.queue, player.activePlaybackQueueIndex, player.isPlaying)
        do {
            let summary = try await self.withTimeout(self.timing.queueDescription) {
                try await describe(queue, index, isPlaying) { [weak self] partial in
                    if !Task.isCancelled {
                        self?.message = .result(partial)
                    }
                }
            }
            await self.apply(.info(summary))
        } catch {
            let lead = switch AIError(error) {
            case .cancelled: ""
            case .notAvailable: "Apple Intelligence wasn't available for a fuller queue analysis, so here's a quick summary:"
            case .timedOut, .sessionBusy: "Queue analysis took too long, so here's a quick summary:"
            default: "I couldn't finish the queue analysis cleanly, so here's a quick summary:"
            }
            if !lead.isEmpty {
                await self.apply(.info("\(lead) \(self.executor.queueSummary())"))
            }
        }
    }

    private func apply(_ outcome: CommandExecutor.Outcome) async {
        switch outcome {
        case let .done(text):
            self.message = .result(text)
            self.activity = .dismissing
            try? await Task.sleep(for: self.timing.autoDismiss)
            if !Task.isCancelled {
                self.dismissAction()
            }
        case let .info(text):
            self.message = .result(text)
        case let .failed(text):
            self.message = .error(text)
        case let .openSearch(query):
            await self.searchRouter(query)
        case .ignored:
            break
        }
    }

    private func withTimeout<Value: Sendable>(
        _ timeout: Duration,
        operation: @escaping @MainActor @Sendable () async throws -> Value
    ) async throws -> Value {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Value.self)
        let work = Task { @MainActor in
            do {
                try await continuation.yield(operation())
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        let timer = Task {
            if await (try? Task.sleep(for: timeout)) != nil {
                continuation.finish(throwing: AIError.timedOut)
            }
        }
        defer {
            work.cancel()
            timer.cancel()
        }
        return try await withTaskCancellationHandler {
            for try await value in stream {
                return value
            }
            throw CancellationError()
        } onCancel: {
            work.cancel()
        }
    }
}
