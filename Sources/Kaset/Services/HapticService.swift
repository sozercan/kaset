import AppKit

@MainActor
enum HapticService {
    enum FeedbackType {
        case playbackAction
        case toggle
        case sliderBoundary
        case navigation
        case success
        case error

        fileprivate var pattern: NSHapticFeedbackManager.FeedbackPattern {
            switch self {
            case .toggle, .navigation: .alignment
            case .sliderBoundary: .levelChange
            case .playbackAction, .success, .error: .generic
            }
        }
    }

    static func perform(_ type: FeedbackType) {
        guard SettingsManager.shared.hapticFeedbackEnabled, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(type.pattern, performanceTime: .now)
    }

    static func playback() {
        self.perform(.playbackAction)
    }

    static func toggle() {
        self.perform(.toggle)
    }

    static func sliderBoundary() {
        self.perform(.sliderBoundary)
    }

    static func navigation() {
        self.perform(.navigation)
    }

    static func success() {
        self.perform(.success)
    }

    static func error() {
        self.perform(.error)
    }
}
