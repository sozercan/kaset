import Foundation

struct Album: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var artists: [Artist]
    var thumbnailURL: URL?
    var year: String?
    var trackCount: Int?
    var libraryTargetId: String?
    var kind: Kind?

    enum Kind: String, Codable, Hashable {
        case album
        case single
        case ep
        case audiobook
    }

    var artistsDisplay: String {
        self.artists.map(\.name).joined(separator: ", ")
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

    var hasNavigableId: Bool {
        !self.id.contains("-") && (self.id.hasPrefix("MPRE") || self.id.hasPrefix("OLAK"))
    }
}

extension Album {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.title = try container.decode(String.self, forKey: .title)
        self.artists = try container.decodeIfPresent([Artist].self, forKey: .artists) ?? []
        self.thumbnailURL = try container.decodeIfPresent(URL.self, forKey: .thumbnailURL)
        self.year = try container.decodeIfPresent(String.self, forKey: .year)
        self.trackCount = try container.decodeIfPresent(Int.self, forKey: .trackCount)
        self.libraryTargetId = try container.decodeIfPresent(String.self, forKey: .libraryTargetId)
        self.kind = try container.decodeIfPresent(String.self, forKey: .kind).flatMap(Kind.init(rawValue:))
    }
}
