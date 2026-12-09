import Foundation
import FoundationModels
import Observation

@available(macOS 26.0, *)
@MainActor
@Observable
final class FoundationModelsService {
    static let shared = FoundationModelsService()

    private static let disabledKey = "intelligence.disabled"

    private(set) var availability: SystemLanguageModel.Availability = .unavailable(.modelNotReady)
    private(set) var isWarmedUp = false

    var isDisabledByUser: Bool {
        didSet {
            self.defaults.set(self.isDisabledByUser, forKey: Self.disabledKey)
        }
    }

    var isAvailable: Bool {
        !self.isDisabledByUser && self.availability == .available
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let logger = DiagnosticsLogger.ai

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isDisabledByUser = defaults.bool(forKey: Self.disabledKey)
    }

    func warmup() async {
        self.refreshAvailability()
        if self.availability == .available {
            LanguageModelSession().prewarm()
        }
        self.isWarmedUp = true
    }

    func refreshAvailability() {
        self.availability = SystemLanguageModel.default.availability
    }

    func prewarm(promptPrefix: String) {
        guard (try? self.checkReady()) != nil else { return }
        LanguageModelSession().prewarm(promptPrefix: Prompt(promptPrefix))
    }

    func createAnalysisSession(instructions: String) -> LanguageModelSession? {
        self.isAvailable ? LanguageModelSession(instructions: instructions) : nil
    }

    func resolveCommand(_ command: String) async throws -> CommandBarParseResult {
        try self.checkReady()
        let session = LanguageModelSession(instructions: CommandBarPrompts.commandBarInstructions())
        return try await session.respond(to: command, generating: CommandBarParseResult.self).content
    }

    func describeQueue(
        _ queue: [Song],
        currentIndex: Int?,
        isPlaying: Bool,
        onPartial: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        try self.checkReady()
        let instructions = CommandBarPrompts.queueDescriptionInstructions()
        let lines = { (limit: Int) in
            CommandBarPrompts.queueTrackLines(from: queue, currentIndex: currentIndex ?? -1, isPlaying: isPlaying, limit: limit)
        }
        let prompt = { (shown: [String]) in
            CommandBarPrompts.queueDescriptionPrompt(
                trackList: shown.joined(separator: "\n"),
                totalTracks: queue.count,
                shownTracks: shown.count
            )
        }
        let fitted = await self.fittedLineCount(
            context: "queue description",
            instructions: instructions,
            lines: lines(20),
            generationSchema: QueueAnalysisSummary.generationSchema,
            promptBuilder: prompt
        )
        let session = LanguageModelSession(instructions: instructions)
        let stream = session.streamResponse(to: prompt(lines(min(max(1, fitted), 20))), generating: QueueAnalysisSummary.self)
        var last: QueueAnalysisSummary.PartiallyGenerated?
        for try await snapshot in stream {
            last = snapshot.content
            snapshot.content.displayText.map(onPartial)
        }
        guard let last, last.opening != nil, last.vibe != nil, last.highlights != nil, let summary = last.summary else {
            throw AIError.decodingFailure
        }
        return summary.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func fittedLineCount(
        context: String,
        instructions: String,
        lines: [String],
        generationSchema: GenerationSchema,
        promptBuilder: ([String]) -> String
    ) async -> Int {
        let budget = PromptBudget(context: context, instructions: instructions, schema: generationSchema)
        return await budget.largestFittingCount(lines.count) { promptBuilder(Array(lines.prefix($0))) }
    }

    func fittedPromptContent(
        context: String,
        instructions: String,
        content: String,
        generationSchema: GenerationSchema,
        promptBuilder: (String) -> String
    ) async -> String {
        let budget = PromptBudget(context: context, instructions: instructions, schema: generationSchema)
        let count = await budget.largestFittingCount(content.count) {
            promptBuilder(PromptBudget.middleTruncate(content, targetLength: $0))
        }
        return PromptBudget.middleTruncate(content, targetLength: count)
    }

    private func checkReady() throws {
        self.refreshAvailability()
        guard self.isAvailable else {
            let reason = switch self.availability {
            case let .unavailable(reason): String(describing: reason)
            default: "Disabled in Kaset settings"
            }
            throw AIError.notAvailable(reason: reason)
        }
        guard SystemLanguageModel.default.supportsLocale(Locale.current) else {
            throw AIError.notAvailable(reason: "Current language or locale is not supported")
        }
    }
}
