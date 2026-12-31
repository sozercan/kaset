import Foundation

struct Playlist: Identifiable, Codable, Hashable {
    static let uploadedSongsBrowseID = "FEmusic_library_privately_owned_tracks"

    let id: String
    let title: String
    let description: String?
    let thumbnailURL: URL?
    let trackCount: Int?
    var author: Artist?
    var canDelete = false
    var moodCategoryEndpoint: MoodCategoryEndpoint?
    var libraryTargetId: String?

    var isAlbum: Bool {
        self.id.hasPrefix("OLAK") || self.id.hasPrefix("MPRE")
    }

    var isUploadedSongs: Bool {
        self.id == Self.uploadedSongsBrowseID
    }

    var supportsLibraryToggle: Bool {
        Self.supportsLibraryToggle(id: self.id)
    }

    static func supportsLibraryToggle(id: String) -> Bool {
        let key = LibraryContentIdentity.playlistKey(for: id)
        return ![LikedMusicPlaylist.id, "RDPN", "SE", Self.uploadedSongsBrowseID].contains(key)
    }

    var requiresPersonalAccountForContinuations: Bool {
        LikedMusicPlaylist.matches(id: self.id) || self.isUploadedSongs || self.canDelete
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
        self.moodCategoryEndpoint = try container.decodeIfPresent(MoodCategoryEndpoint.self, forKey: .moodCategoryEndpoint)
        self.libraryTargetId = try container.decodeIfPresent(String.self, forKey: .libraryTargetId)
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

@dynamicMemberLookup
struct PlaylistDetail: Identifiable {
    func displayTitle(for route: Playlist) -> String {
        guard route.title.isEmpty, route.isAlbum, self.title == "Unknown Playlist" || self.title.isEmpty else { return self.title }
        return String(localized: "Album")
    }

    let playlist: Playlist
    let tracks: [Song]
    let duration: String?

    init(playlist: Playlist, tracks: [Song], duration: String? = nil, libraryTargetId: String? = nil) {
        var playlist = playlist
        playlist.libraryTargetId = libraryTargetId ?? playlist.libraryTargetId
        self.playlist = playlist
        self.tracks = tracks
        self.duration = duration
    }

    subscript<Value>(dynamicMember keyPath: KeyPath<Playlist, Value>) -> Value {
        self.playlist[keyPath: keyPath]
    }

    var id: String {
        self.playlist.id
    }

    var resolvedTrackCount: Int {
        self.playlist.trackCount ?? self.tracks.count
    }

    var trackCountDisplay: String {
        let count = self.resolvedTrackCount
        return count == 1 ? "1 song" : "\(count.formatted()) songs"
    }
}

struct PlaylistTracksResponse {
    let detail: PlaylistDetail
    let continuationToken: String?

    var hasMore: Bool {
        self.continuationToken != nil
    }
}

struct PlaylistContinuationResponse {
    let tracks: [Song]
    let continuationToken: String?

    var hasMore: Bool {
        self.continuationToken != nil
    }
}
