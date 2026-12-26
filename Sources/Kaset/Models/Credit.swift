import Foundation

enum Credit: Hashable {
    case text(String)
    case artist(Artist)
    case show(id: String, name: String)

    var name: String {
        switch self {
        case let .text(name), let .show(_, name): name
        case let .artist(artist): artist.name
        }
    }

    var artist: Artist? {
        guard case let .artist(artist) = self else { return nil }
        return artist
    }

    var linkID: String? {
        switch self {
        case .text: nil
        case let .artist(artist): artist.id.rawValue
        case let .show(id, _): id
        }
    }

    var destination: MusicDestination? {
        switch self {
        case .text:
            nil
        case let .artist(artist):
            .artist(artist)
        case let .show(id, name):
            .podcast(PodcastShow(id: id, title: name, author: nil, description: nil, thumbnailURL: nil, episodeCount: nil))
        }
    }
}

extension Credit: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, name
    }

    init(from decoder: any Decoder) throws {
        let artist = try Artist(from: decoder)
        if artist.id.isChannel {
            self = .artist(artist)
        } else if case let .podcastShow(id) = BrowseTarget(browseId: artist.id.rawValue) {
            self = .show(id: id, name: artist.name)
        } else {
            self = .text(artist.name)
        }
    }

    func encode(to encoder: any Encoder) throws {
        if case let .artist(artist) = self {
            try artist.encode(to: encoder)
        } else {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(self.linkID ?? "", forKey: .id)
            try container.encode(self.name, forKey: .name)
        }
    }
}

extension [Credit] {
    var displayText: String {
        self.map(\.name).joined(separator: ", ")
    }

    var linked: Credit? {
        self.first { $0.linkID != nil }
    }

    var unique: [Credit] {
        var seen = Set<String>()
        return self.filter { seen.insert($0.linkID ?? $0.name.lowercased()).inserted }
    }
}
