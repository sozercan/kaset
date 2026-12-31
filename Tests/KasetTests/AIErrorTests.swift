import Foundation
import FoundationModels
import Testing
@testable import Kaset

struct AIErrorTests {
    @Test("Framework and task errors map to app errors")
    func mapsErrors() {
        guard #available(macOS 26.0, *) else { return }
        let context = LanguageModelSession.GenerationError.Context(debugDescription: "test")

        #expect(Self.kind(LanguageModelSession.GenerationError.exceededContextWindowSize(context)) == "contextWindowExceeded")
        #expect(Self.kind(LanguageModelSession.GenerationError.guardrailViolation(context)) == "contentBlocked")
        #expect(Self.kind(LanguageModelSession.GenerationError.assetsUnavailable(context)) == "notAvailable")
        #expect(Self.kind(LanguageModelSession.GenerationError.decodingFailure(context)) == "decodingFailure")
        #expect(Self.kind(LanguageModelSession.GenerationError.concurrentRequests(context)) == "sessionBusy")
        #expect(Self.kind(CancellationError()) == "cancelled")
        #expect(Self.kind(URLError(.badURL)) == "unknown")
    }

    @Test("User messages combine description and recovery, and hide cancellation")
    func userMessages() {
        guard #available(macOS 26.0, *) else { return }

        #expect(AIError.contextWindowExceeded.userMessage == "That request was too complex. Try a shorter request or select fewer items.")
        #expect(AIError.sessionBusy.userMessage == "Please wait for the current request to finish")
        #expect(AIError.notAvailable(reason: "Off").userMessage?.hasPrefix("Apple Intelligence unavailable: Off") == true)
        #expect(AIError.cancelled.userMessage == nil)
        #expect(AIError.message(for: CancellationError(), context: "test") == nil)
        #expect(AIError.message(for: AIError.contentBlocked, context: "test") == "I can't help with that request. Try rephrasing your request.")
    }

    @Test("Only capacity and availability failures fall back to local parsing")
    func fallbackEligibility() {
        guard #available(macOS 26.0, *) else { return }
        let eligible: [AIError] = [.contextWindowExceeded, .decodingFailure, .notAvailable(reason: ""), .sessionBusy, .timedOut]
        let ineligible: [AIError] = [.contentBlocked, .cancelled, .unknown(underlying: URLError(.badURL))]

        #expect(!eligible.map(\.isFallbackEligible).contains(false))
        #expect(!ineligible.map(\.isFallbackEligible).contains(true))
    }

    #if compiler(>=6.4)
        @Test("macOS 27 framework errors map to app errors")
        func mapsMacOS27Errors() {
            guard #available(macOS 27.0, *) else { return }

            #expect(Self.kind(LanguageModelError.contextSizeExceeded(.init(contextSize: 4096, tokenCount: 5000, debugDescription: "test"))) == "contextWindowExceeded")
            #expect(Self.kind(LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "test"))) == "sessionBusy")
            #expect(Self.kind(LanguageModelError.refusal(.init(explanation: "test", debugDescription: "test"))) == "contentBlocked")
            #expect(Self.kind(LanguageModelError.unsupportedLanguageOrLocale(.init(languageCode: .english, debugDescription: "test"))) == "notAvailable")
            #expect(Self.kind(LanguageModelError.timeout(.init(debugDescription: "test"))) == "timedOut")
            #expect(Self.kind(LanguageModelError.unsupportedCapability(.init(capability: .vision, debugDescription: "test"))) == "unknown")
            #expect(Self.kind(GeneratedContent.ParsingError(rawContent: "{}", debugDescription: "test")) == "decodingFailure")
            #expect(Self.kind(LanguageModelSession.Error.concurrentRequests) == "sessionBusy")
            #expect(Self.kind(LanguageModelSession.Error.transcriptMutationWhileResponding) == "unknown")
            #expect(Self.kind(SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "test"))) == "notAvailable")
        }
    #endif

    @available(macOS 26.0, *)
    private static func kind(_ error: any Error) -> String {
        switch AIError(error) {
        case .contextWindowExceeded: "contextWindowExceeded"
        case .decodingFailure: "decodingFailure"
        case .contentBlocked: "contentBlocked"
        case .cancelled: "cancelled"
        case .notAvailable: "notAvailable"
        case .sessionBusy: "sessionBusy"
        case .timedOut: "timedOut"
        case .unknown: "unknown"
        }
    }
}
