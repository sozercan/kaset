import Foundation

struct Album: Identifiable, Codable, Hashable {
    let id: AlbumID
    var title: String?
    var artists: [Credit]
    var thumbnailURL: URL?
    var year: String?
    var trackCount: Int?
    var libraryTargetId: PlaylistID?
    var kind: Kind?

    enum Kind: String, Codable, Hashable {
        case album
        case single
        case ep
        case audiobook
    }

    var displayTitle: String {
        self.title ?? String(localized: "Unknown Album")
    }

    var artistsDisplay: String {
        self.artists.displayText
    }

    var kindLabel: String {
        switch self.kind {
        case .album, nil: String(localized: "Album")
        case .single: String(localized: "Single")
        case .ep: String(localized: "EP")
        case .audiobook: String(localized: "Audiobook")
        }
    }

    var systemImage: String {
        switch self.kind {
        case .album, .ep, nil: "square.stack"
        case .single: "music.note"
        case .audiobook: "books.vertical"
        }
    }
}

extension Album {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(AlbumID.self, forKey: .id)
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        self.artists = try container.decodeIfPresent([Credit].self, forKey: .artists) ?? []
        self.thumbnailURL = try container.decodeIfPresent(URL.self, forKey: .thumbnailURL)
        self.year = try container.decodeIfPresent(String.self, forKey: .year)
        self.trackCount = try container.decodeIfPresent(Int.self, forKey: .trackCount)
        self.libraryTargetId = try container.decodeIfPresent(PlaylistID.self, forKey: .libraryTargetId)
        self.kind = try container.decodeIfPresent(String.self, forKey: .kind).flatMap(Kind.init(rawValue:))
    }
}
