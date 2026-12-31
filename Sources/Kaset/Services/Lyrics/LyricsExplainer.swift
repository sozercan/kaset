import Foundation
import FoundationModels
import Observation

@available(macOS 26.0, *)
@MainActor
@Observable
final class LyricsExplainer {
    enum State {
        case idle
        case explaining(LyricsSummary.PartiallyGenerated?)
        case explained(LyricsSummary, isShown: Bool)
        case failed(String)
    }

    private(set) var state = State.idle
    private let logger = DiagnosticsLogger.ai
    @ObservationIgnored private var explanation: Task<Void, Never>?

    var isExplaining: Bool {
        if case .explaining = self.state {
            return true
        }
        return false
    }

    var isShown: Bool {
        if case let .explained(_, isShown) = self.state {
            return isShown
        }
        return false
    }

    func reset() {
        self.explanation?.cancel()
        self.explanation = nil
        self.state = .idle
    }

    func toggle(lyrics: LyricResult, track: Song) async {
        switch self.state {
        case let .explained(summary, isShown):
            self.state = .explained(summary, isShown: !isShown)
        case .explaining:
            return
        case .idle, .failed:
            await self.explain(lyrics: lyrics, track: track)
        }
    }

    func explain(lyrics: LyricResult, track: Song) async {
        self.explanation?.cancel()
        let task = Task { await self.run(lyrics: lyrics, track: track) }
        self.explanation = task
        await task.value
    }

    private func update(_ state: State) {
        guard !Task.isCancelled else { return }
        self.state = state
    }

    private func run(lyrics: LyricResult, track: Song) async {
        let text = switch lyrics {
        case let .synced(synced): synced.lines.map(\.text).joined(separator: "\n")
        case let .plain(plain): plain.text
        case .unavailable: ""
        }
        guard !text.isEmpty else { return }
        self.update(.explaining(nil))
        self.logger.info("Explaining lyrics for: \(track.title)")
        let version = FoundationModelsPromptVersion.current
        let instructions = FoundationModelsPromptLibrary.lyricsExplanationInstructions(version: version)
        guard let session = FoundationModelsService.shared.createAnalysisSession(instructions: instructions) else {
            self.logger.warning("Apple Intelligence not available for lyrics explanation")
            self.update(.failed(String(localized: "Apple Intelligence is not available")))
            return
        }
        let prompt = { (lyrics: String) in
            FoundationModelsPromptLibrary.lyricsExplanationPrompt(
                trackTitle: track.title,
                artistsDisplay: track.artistsDisplay,
                lyrics: lyrics,
                version: version
            )
        }
        let fitted = await FoundationModelsService.shared.fittedPromptContent(
            context: "lyrics explanation",
            instructions: instructions,
            content: text,
            generationSchema: LyricsSummary.generationSchema,
            promptBuilder: prompt
        )
        await self.stream(session.streamResponse(to: prompt(fitted), generating: LyricsSummary.self))
    }

    private func stream(_ stream: LanguageModelSession.ResponseStream<LyricsSummary>) async {
        var partial: LyricsSummary.PartiallyGenerated?
        do {
            for try await snapshot in stream {
                partial = snapshot.content
                self.update(.explaining(partial))
            }
            if let mood = partial?.mood, let themes = partial?.themes, let explanation = partial?.explanation {
                self.update(.explained(LyricsSummary(themes: themes, mood: mood, explanation: explanation), isShown: true))
                self.logger.info("Generated lyrics explanation: mood=\(mood), themes=\(themes.joined(separator: ", "))")
                return
            }
        } catch {
            if let message = AIError.message(for: error, context: "lyrics explanation") {
                self.update(.failed(message))
                return
            }
        }
        self.update(.idle)
    }
}
