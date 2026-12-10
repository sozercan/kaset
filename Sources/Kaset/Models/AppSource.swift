enum AppSource: String, CaseIterable, Identifiable {
    case music
    case video

    var id: String {
        self.rawValue
    }

    var displayName: String {
        self == .music ? String(localized: "Music") : String(localized: "YouTube")
    }

    var icon: String {
        self == .music ? "music.note" : "play.rectangle.fill"
    }
}

enum AppExperience: String, CaseIterable, Identifiable {
    case both
    case musicOnly
    case videoOnly

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .both: String(localized: "Music & YouTube")
        case .musicOnly: String(localized: "Music Only")
        case .videoOnly: String(localized: "YouTube Only")
        }
    }

    var includesMusic: Bool {
        self != .videoOnly
    }

    var includesVideo: Bool {
        self != .musicOnly
    }

    var showsSourceToggle: Bool {
        self == .both
    }

    func resolvedSource(for requested: AppSource) -> AppSource {
        switch self {
        case .both: requested
        case .musicOnly: .music
        case .videoOnly: .video
        }
    }

    func allows(_ content: URLHandler.ParsedContent) -> Bool {
        if case .youtubeVideo = content {
            return self.includesVideo
        }
        return self.includesMusic
    }
}
