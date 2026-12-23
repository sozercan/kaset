import Foundation

enum SidebarSection: String, CaseIterable {
    case discover
    case collection
    case playlists
    case videoDiscover
    case videoCollection

    var title: String {
        switch self {
        case .discover, .videoDiscover: String(localized: "Discover")
        case .collection, .videoCollection: String(localized: "Collection")
        case .playlists: String(localized: "Playlists")
        }
    }
}
