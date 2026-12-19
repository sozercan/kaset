import Foundation

enum NavigationItem: String, Hashable, CaseIterable, Identifiable {
    case home = "Home"
    case explore = "Explore"
    case search = "Search"
    case charts = "Charts"
    case moodsAndGenres = "Moods & Genres"
    case newReleases = "New Releases"
    case podcasts = "Podcasts"
    case likedMusic = "Liked Music"
    case library = "Library"
    case history = "History"
    case downloads = "Downloads"

    var id: String {
        self.rawValue
    }

    var displayName: String {
        self.presentation.title
    }

    var icon: String {
        self.presentation.icon
    }

    var requiresSignIn: Bool {
        [.likedMusic, .library, .history].contains(self)
    }

    var accessibilityID: String {
        "sidebar.\(String(describing: self))"
    }

    private var presentation: (title: String, icon: String) {
        switch self {
        case .home: (String(localized: "Home"), "house")
        case .explore: (String(localized: "Explore"), "globe")
        case .search: (String(localized: "Search"), "magnifyingglass")
        case .charts: (String(localized: "Charts"), "chart.line.uptrend.xyaxis")
        case .moodsAndGenres: (String(localized: "Moods & Genres"), "theatermask.and.paintbrush")
        case .newReleases: (String(localized: "New Releases"), "sparkles")
        case .podcasts: (String(localized: "Podcasts"), "mic.fill")
        case .likedMusic: (String(localized: "Liked Music"), "heart.fill")
        case .library: (String(localized: "Library"), "square.stack.fill")
        case .history: (String(localized: "History"), "clock.arrow.circlepath")
        case .downloads: (String(localized: "Downloads"), "arrow.down.circle.fill")
        }
    }
}
