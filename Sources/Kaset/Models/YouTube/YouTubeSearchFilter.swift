import Foundation

enum YouTubeSearchFilter: String, CaseIterable, Identifiable {
    case all
    case videos
    case channels
    case playlists

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .all: String(localized: "All")
        case .videos: String(localized: "Videos")
        case .channels: String(localized: "Channels")
        case .playlists: String(localized: "Playlists")
        }
    }

    var params: String? {
        switch self {
        case .all: nil
        case .videos: "EgIQAQ=="
        case .channels: "EgIQAg=="
        case .playlists: "EgIQAw=="
        }
    }
}
