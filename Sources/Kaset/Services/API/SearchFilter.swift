import Foundation

enum SearchFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case songs = "Songs"
    case videos = "Videos"
    case albums = "Albums"
    case artists = "Artists"
    case profiles = "Profiles"
    case featuredPlaylists = "Featured playlists"
    case communityPlaylists = "Community playlists"
    case podcasts = "Podcasts"
    case episodes = "Episodes"
    case playlists = "Playlists"

    static let chips = Self.allCases.filter { $0 != .playlists }

    var id: String {
        self.rawValue
    }

    var displayName: String {
        String(localized: String.LocalizationValue(self.rawValue))
    }

    var params: String? {
        switch self {
        case .all: nil
        case .songs: "EgWKAQIIAWoMEA4QChADEAQQCRAF"
        case .videos: "EgWKAQIQAWoMEA4QChADEAQQCRAF"
        case .albums: "EgWKAQIYAWoMEA4QChADEAQQCRAF"
        case .artists: "EgWKAQIgAWoMEA4QChADEAQQCRAF"
        case .profiles: "EgWKAQJYAWoMEA4QChADEAQQCRAF"
        case .playlists: "EgWKAQIoAWoMEA4QChADEAQQCRAF"
        case .featuredPlaylists: "EgeKAQQoADgBagwQDhAKEAMQBBAJEAU="
        case .communityPlaylists: "EgeKAQQoAEABagwQDhAKEAMQBBAJEAU="
        case .podcasts: "EgWKAQJQAWoQEBAQCRAEEAMQBRAKEBUQEQ%3D%3D"
        case .episodes: "EgWKAQJIAWoMEA4QChADEAQQCRAF"
        }
    }

    func matches(_ item: SearchResultItem) -> Bool {
        switch (self, item) {
        case (.all, _), (.songs, .song), (.videos, .video), (.albums, .album), (.albums, .audiobook),
             (.artists, .artist), (.profiles, .profile), (.podcasts, .podcastShow), (.episodes, .podcastEpisode),
             (.featuredPlaylists, .playlist), (.communityPlaylists, .playlist), (.playlists, .playlist):
            true
        default:
            false
        }
    }
}
