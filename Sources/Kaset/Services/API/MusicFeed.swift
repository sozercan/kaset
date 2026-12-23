import Foundation

enum MusicFeed: Hashable, Sendable {
    case home
    case explore
    case charts
    case moodsAndGenres
    case newReleases
    case history
    case page(BrowseEndpoint)

    var body: JSON {
        switch self {
        case .home: ["browseId": "FEmusic_home"]
        case .explore: ["browseId": "FEmusic_explore"]
        case .charts: ["browseId": "FEmusic_charts"]
        case .moodsAndGenres: ["browseId": "FEmusic_moods_and_genres"]
        case .newReleases: ["browseId": "FEmusic_new_releases"]
        case .history: ["browseId": "FEmusic_history"]
        case let .page(endpoint):
            endpoint.params.map { ["browseId": .string(endpoint.browseId), "params": .string($0)] } ?? ["browseId": .string(endpoint.browseId)]
        }
    }
}
