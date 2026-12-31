import Foundation

enum YouTubePlaybackIntent: Equatable {
    case play
    case stalled
    case resume(issuedAt: Double)
    case pause(explicit: Bool)

    var wantsPlayback: Bool {
        if case .pause = self {
            return false
        }
        return true
    }

    var awaitsPlayback: Bool {
        switch self {
        case .play, .resume: true
        case .stalled, .pause: false
        }
    }

    func reconciled(
        with update: YouTubePlaybackUpdate,
        isPlaying: Bool,
        wasPlaying: Bool,
        isLoading: Bool,
        isConcluded: Bool
    ) -> Self {
        if isPlaying {
            switch self {
            case let .resume(issuedAt):
                let isCurrent = update.eventIssuedAtMilliseconds.map { $0 >= issuedAt } ?? true
                return isCurrent && !update.nativePausePending ? .play : self
            case .pause(explicit: false):
                return update.nativePausePending || (isConcluded && !update.hasReadyMedia) ? self : .play
            case .stalled:
                return .play
            case .play, .pause:
                return self
            }
        }
        guard update.hasReadyMedia else { return self }
        if wasPlaying, !update.isAd, !isLoading, self == .play || self == .stalled {
            return .pause(explicit: false)
        }
        return self == .play ? .stalled : self
    }
}
