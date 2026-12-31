enum YouTubeVideoWindowFullscreenPhase: Equatable {
    case windowed
    case entering
    case fullscreen
    case exiting

    var blocksWindowedControls: Bool {
        self != .windowed
    }

    var isTransitioning: Bool {
        self == .entering || self == .exiting
    }

    static func settled(isFullScreen: Bool) -> Self {
        isFullScreen ? .fullscreen : .windowed
    }
}
