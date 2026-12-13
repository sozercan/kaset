import Foundation

struct Album: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let artists: [Artist]
    let thumbnailURL: URL?
    let year: String?
    let trackCount: Int?
    var libraryTargetId: String?

    var artistsDisplay: String {
        self.artists.map(\.name).joined(separator: ", ")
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
    }
}
