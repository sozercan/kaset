import Foundation

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case playlists = "Playlists"
    case albums = "Albums"
    case uploads = "Uploads"
    case artists = "Artists"
    case podcasts = "Podcasts"

    var id: String {
        self.rawValue
    }

    var icon: String {
        switch self {
        case .all: "square.grid.2x2"
        case .playlists: "music.note.list"
        case .albums: "square.stack"
        case .uploads: "tray.and.arrow.up.fill"
        case .artists: "person.fill"
        case .podcasts: "mic.fill"
        }
    }

    var displayName: String {
        switch self {
        case .all: String(localized: "All")
        case .playlists: String(localized: "Playlists")
        case .albums: String(localized: "Albums")
        case .uploads: String(localized: "Uploads")
        case .artists: String(localized: "Artists")
        case .podcasts: String(localized: "Podcasts")
        }
    }

    var emptyTitle: String {
        switch self {
        case .all: String(localized: "Your library is empty")
        case .playlists: String(localized: "No playlists yet")
        case .albums: String(localized: "No albums yet")
        case .uploads: String(localized: "No uploaded songs yet")
        case .artists: String(localized: "No artists yet")
        case .podcasts: String(localized: "No podcasts yet")
        }
    }

    var emptyMessage: String {
        switch self {
        case .all: String(localized: "Save playlists, follow artists, and subscribe to podcasts on YouTube Music to see them here.")
        case .playlists: String(localized: "Create or save playlists on YouTube Music to see them here.")
        case .albums: String(localized: "Save albums on YouTube Music to see them here.")
        case .uploads: String(localized: "Upload songs to YouTube Music to browse them here.")
        case .artists: String(localized: "Follow artists on YouTube Music to see them here.")
        case .podcasts: String(localized: "Subscribe to podcasts on YouTube Music to see them here.")
        }
    }
}
