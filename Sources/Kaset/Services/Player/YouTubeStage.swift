enum YouTubeSurfaceHost: Hashable {
    case watchPage(videoId: String)
    case shorts(videoId: String)
}

enum YouTubeSurface: Equatable {
    case none
    case docked(YouTubeSurfaceHost)
    case parked(YouTubeSurfaceHost)
    case floating
    case fullView

    var host: YouTubeSurfaceHost? {
        switch self {
        case let .docked(host), let .parked(host): host
        case .none, .floating, .fullView: nil
        }
    }

    var isInWindow: Bool {
        self == .floating || self == .fullView
    }
}

enum YouTubeSurfacePage: Equatable {
    case watch(YouTubePlayingVideo)
    case shorts([YouTubePlayingVideo])

    func host(for videoId: String) -> YouTubeSurfaceHost? {
        switch self {
        case let .watch(video): video.videoId == videoId ? .watchPage(videoId: videoId) : nil
        case let .shorts(lineup): lineup.contains { $0.videoId == videoId } ? .shorts(videoId: videoId) : nil
        }
    }

    func shorts(around videoId: String) -> (previous: YouTubePlayingVideo?, next: YouTubePlayingVideo?)? {
        guard case let .shorts(lineup) = self, let index = lineup.firstIndex(where: { $0.videoId == videoId }) else { return nil }
        return (lineup.prefix(index).last, lineup.dropFirst(index + 1).first)
    }

    func isHosting(_ surface: YouTubeSurface) -> Bool {
        switch (self, surface.host) {
        case let (.watch(video), .watchPage(videoId)?): video.videoId == videoId
        case (.shorts, .shorts?): true
        default: false
        }
    }

    fileprivate func isSamePlace(as other: Self) -> Bool {
        switch (self, other) {
        case let (.watch(video), .watch(otherVideo)): video.videoId == otherVideo.videoId
        case (.shorts, .shorts): true
        case (.watch, .shorts), (.shorts, .watch): false
        }
    }
}

struct YouTubeStage: Equatable {
    private(set) var surface = YouTubeSurface.none
    private(set) var page: YouTubeSurfacePage?

    mutating func dock(_ videoId: String) {
        self.surface = .docked(self.host(for: videoId))
    }

    mutating func follow(_ videoId: String) {
        switch self.surface {
        case .docked: self.surface = .docked(self.host(for: videoId))
        case .parked: self.surface = .parked(self.host(for: videoId))
        case .none, .floating, .fullView: break
        }
    }

    mutating func park() {
        guard case let .docked(host) = self.surface else { return }
        self.surface = .parked(host)
    }

    mutating func float() {
        self.surface = .floating
    }

    mutating func enterFullView() {
        guard case .docked = self.surface else { return }
        self.surface = .fullView
    }

    mutating func clear() {
        self.surface = .none
    }

    mutating func appear(_ page: YouTubeSurfacePage, playing videoId: String?) {
        let isNewPage = self.page?.isSamePlace(as: page) != true
        self.page = page
        guard isNewPage, self.surface != .fullView, let host = videoId.flatMap(page.host) else { return }
        self.surface = .docked(host)
    }

    mutating func disappear(_ page: YouTubeSurfacePage) {
        guard self.page?.isSamePlace(as: page) == true else { return }
        self.page = nil
    }

    private func host(for videoId: String) -> YouTubeSurfaceHost {
        self.page?.host(for: videoId) ?? .watchPage(videoId: videoId)
    }
}
