import Foundation

struct BrowseEndpoint: Hashable {
    enum Page {
        case sections
        case podcasts
    }

    let browseId: String
    var params: String?

    var page: Page {
        ["FEmusic_podcasts", "FEmusic_non_music_audio"].contains(self.browseId) ? .podcasts : .sections
    }
}

struct BrowseLink: Hashable {
    let title: String
    let endpoint: BrowseEndpoint
    var stripeColor: String?
    var thumbnailURL: URL?
}
