import Foundation
import FoundationModels

@available(macOS 26.0, *)
@MainActor
struct PromptBudget {
    let context: String
    let instructions: String
    let schema: GenerationSchema

    static func middleTruncate(
        _ text: String,
        targetLength: Int,
        marker: String = "\n...[truncated]...\n"
    ) -> String {
        guard targetLength > 0 else { return "" }
        guard text.count > targetLength else { return text }
        guard targetLength > marker.count else {
            return String(text.prefix(targetLength))
        }

        let remainingLength = targetLength - marker.count
        let leadingLength = (remainingLength + 1) / 2
        let trailingLength = remainingLength / 2

        return String(text.prefix(leadingLength)) + marker + String(text.suffix(trailingLength))
    }

    static func largestFitting(upTo maxCount: Int, fits: (Int) async -> Bool) async -> Int {
        var low = 0
        var high = maxCount
        var best = 0
        while low <= high {
            let mid = (low + high) / 2
            if await fits(mid) {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return best
    }

    func largestFittingCount(_ maxCount: Int, prompt: (Int) -> String) async -> Int {
        #if compiler(>=6.3)
            guard #available(macOS 26.4, *), maxCount > 0, let full = await self.measure(prompt(maxCount)) else { return maxCount }
            let limit = max(0, full.contextSize - 1024)
            guard full.tokens > limit else { return maxCount }
            let fitted = await Self.largestFitting(upTo: maxCount) { count in
                await self.measure(prompt(count)).map { $0.tokens <= limit } ?? false
            }
            DiagnosticsLogger.ai.info("Trimmed \(self.context, privacy: .public) from \(maxCount, privacy: .public) to \(fitted, privacy: .public)")
            return fitted
        #else
            return maxCount
        #endif
    }

    #if compiler(>=6.3)
        @available(macOS 26.4, *)
        private func measure(_ prompt: String) async -> (tokens: Int, contextSize: Int)? {
            let model = SystemLanguageModel.default
            do {
                let tokens = try await model.tokenCount(for: Instructions(self.instructions))
                    + model.tokenCount(for: prompt)
                    + model.tokenCount(for: self.schema)
                return (tokens, model.contextSize)
            } catch {
                DiagnosticsLogger.ai.warning("Unable to measure \(self.context, privacy: .public) prompt: \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }
    #endif
}
