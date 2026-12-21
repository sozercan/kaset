import Foundation

enum MusicPlaybackState: Equatable {
    case idle
    case loading
    case playing
    case paused
    case buffering
    case ended
    case error(String)

    var isPlaying: Bool {
        self == .playing
    }

    func updated(isPlaying: Bool, isBuffering: Bool) -> Self {
        switch (isPlaying, self) {
        case (true, _): .playing
        case (false, _) where isBuffering: .buffering
        case (false, .loading), (false, .ended): self
        case (false, _): .paused
        }
    }
}

enum MusicRepeatMode: String {
    case off
    case all
    case one

    var next: MusicRepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

enum MusicShuffleMode: String, CaseIterable, Codable {
    case off
    case on
    case smart
}
