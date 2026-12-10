import Foundation
import FoundationModels

@available(macOS 26.0, *)
enum AIError: LocalizedError {
    case contextWindowExceeded
    case decodingFailure
    case contentBlocked
    case cancelled
    case notAvailable(reason: String)
    case sessionBusy
    case timedOut
    case unknown(underlying: any Error)

    init(_ error: any Error) {
        if let error = error as? AIError {
            self = error
        } else if let error = error as? LanguageModelSession.GenerationError {
            self = Self.map(error)
        } else if error is CancellationError {
            self = .cancelled
        } else {
            self = Self.mapMacOS27(error) ?? .unknown(underlying: error)
        }
    }

    var errorDescription: String? {
        switch self {
        case .contextWindowExceeded: "That request was too complex"
        case .decodingFailure: "I couldn't understand that request"
        case .contentBlocked: "I can't help with that request"
        case .cancelled: "Request was cancelled"
        case let .notAvailable(reason): "Apple Intelligence unavailable: \(reason)"
        case .sessionBusy: "Please wait for the current request to finish"
        case .timedOut: "That took too long"
        case let .unknown(error): "Something went wrong: \(error.localizedDescription)"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .contextWindowExceeded: "Try a shorter request or select fewer items."
        case .decodingFailure: "Try a simpler or more specific command."
        case .contentBlocked: "Try rephrasing your request."
        case .notAvailable: "Check that Apple Intelligence is enabled in System Settings."
        case .timedOut: "Try again or use a simpler command."
        case .unknown: "Try again or restart the app."
        case .cancelled, .sessionBusy: nil
        }
    }

    var userMessage: String? {
        if case .cancelled = self {
            return nil
        }
        return [self.errorDescription, self.recoverySuggestion].compactMap(\.self).joined(separator: ". ")
    }

    var isFallbackEligible: Bool {
        switch self {
        case .contextWindowExceeded, .decodingFailure, .notAvailable, .sessionBusy, .timedOut: true
        case .contentBlocked, .cancelled, .unknown: false
        }
    }

    static func message(for error: any Error, context: String) -> String? {
        DiagnosticsLogger.ai.error("AI error in \(context): \(error.localizedDescription)")
        return AIError(error).userMessage
    }

    private static func map(_ error: LanguageModelSession.GenerationError) -> AIError {
        switch error {
        case .exceededContextWindowSize: .contextWindowExceeded
        case .guardrailViolation, .refusal: .contentBlocked
        case .assetsUnavailable: .notAvailable(reason: "Model assets are not available")
        case .unsupportedLanguageOrLocale: .notAvailable(reason: "Language not supported")
        case .decodingFailure: .decodingFailure
        case .rateLimited, .concurrentRequests: .sessionBusy
        case .unsupportedGuide: .unknown(underlying: error)
        @unknown default: .unknown(underlying: error)
        }
    }

    private static func mapMacOS27(_ error: any Error) -> AIError? {
        #if compiler(>=6.4)
            guard #available(macOS 27.0, *) else { return nil }
            if let error = error as? LanguageModelError {
                return switch error {
                case .contextSizeExceeded: .contextWindowExceeded
                case .rateLimited: .sessionBusy
                case .guardrailViolation, .refusal: .contentBlocked
                case .unsupportedLanguageOrLocale: .notAvailable(reason: "Language not supported")
                case .timeout: .timedOut
                default: .unknown(underlying: error)
                }
            }
            if let error = error as? LanguageModelSession.Error, case .concurrentRequests = error {
                return .sessionBusy
            }
            if error is GeneratedContent.ParsingError {
                return .decodingFailure
            }
            if let error = error as? SystemLanguageModel.Error, case .assetsUnavailable = error {
                return .notAvailable(reason: "Model assets are not available")
            }
            return nil
        #else
            return nil
        #endif
    }
}
