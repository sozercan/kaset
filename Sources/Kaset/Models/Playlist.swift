import Foundation

struct Playlist: Identifiable, Codable, Hashable {
    let id: PlaylistID
    var title: String?
    var description: String?
    var thumbnailURL: URL?
    var trackCount: Int?
    var author: Credit?
    var canDelete = false

    var displayTitle: String {
        self.title ?? String(localized: "Unknown Playlist")
    }

    var trackCountDisplay: String {
        guard let count = trackCount else { return "" }
        return count == 1 ? "1 song" : "\(count) songs"
    }
}

extension Playlist {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(PlaylistID.self, forKey: .id)
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.thumbnailURL = try container.decodeIfPresent(URL.self, forKey: .thumbnailURL)
        self.trackCount = try container.decodeIfPresent(Int.self, forKey: .trackCount)
        let author = (try? container.decode(Credit.self, forKey: .author))
            ?? (try? container.decode(String.self, forKey: .author)).map(Credit.text)
        self.author = if case let .text(name) = author {
            ParsingHelpers.normalizedLegacyPlaylistAuthorName(name).map(Credit.text)
        } else {
            author
        }
        self.canDelete = (try? container.decode(Bool.self, forKey: .canDelete)) ?? false
    }
}

struct AddToPlaylistMenu: Codable, Hashable {
    let title: String?
    let options: [AddToPlaylistOption]
    let canCreatePlaylist: Bool
}

struct AddToPlaylistOption: Identifiable, Codable, Hashable {
    let playlistId: PlaylistID
    let title: String
    let subtitle: String?
    let thumbnailURL: URL?
    let isSelected: Bool
    let privacyStatus: PlaylistPrivacyStatus?

    var id: PlaylistID {
        self.playlistId
    }
}

enum PlaylistPrivacyStatus: String, Codable, Hashable, CaseIterable {
    case `public` = "PUBLIC"
    case unlisted = "UNLISTED"
    case `private` = "PRIVATE"
}
