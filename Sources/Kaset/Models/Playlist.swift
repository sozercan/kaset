import Foundation

struct Playlist: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var description: String?
    var thumbnailURL: URL?
    var trackCount: Int?
    var author: Artist?
    var canDelete = false

    var isRadio: Bool {
        let key = LibraryContentIdentity.playlistKey(for: self.id)
        return key.hasPrefix("RD") && key != "RDPN"
    }

    var supportsLibraryToggle: Bool {
        Self.supportsLibraryToggle(id: self.id)
    }

    static func supportsLibraryToggle(id: String) -> Bool {
        let key = LibraryContentIdentity.playlistKey(for: id)
        return ![LikedMusicPlaylist.id, "RDPN", "SE"].contains(key)
    }

    var trackCountDisplay: String {
        guard let count = trackCount else { return "" }
        return count == 1 ? "1 song" : "\(count) songs"
    }
}

extension Playlist {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.title = try container.decode(String.self, forKey: .title)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.thumbnailURL = try container.decodeIfPresent(URL.self, forKey: .thumbnailURL)
        self.trackCount = try container.decodeIfPresent(Int.self, forKey: .trackCount)
        if let legacyAuthor = try? container.decode(String.self, forKey: .author) {
            self.author = Artist.inline(name: legacyAuthor, namespace: "playlist-author")
        } else {
            self.author = try? container.decode(Artist.self, forKey: .author)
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
    let playlistId: String
    let title: String
    let subtitle: String?
    let thumbnailURL: URL?
    let isSelected: Bool
    let privacyStatus: PlaylistPrivacyStatus?

    var id: String {
        self.playlistId
    }
}

enum PlaylistPrivacyStatus: String, Codable, Hashable, CaseIterable {
    case `public` = "PUBLIC"
    case unlisted = "UNLISTED"
    case `private` = "PRIVATE"
}
