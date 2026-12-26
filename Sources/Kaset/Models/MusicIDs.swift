import Foundation

protocol MusicID: Hashable, Codable, Sendable, CustomStringConvertible, ExpressibleByStringInterpolation where StringLiteralType == String {
    var rawValue: String { get }

    init(_ id: String)
}

extension MusicID {
    var description: String {
        self.rawValue
    }

    init(stringLiteral value: String) {
        self.init(value)
    }

    init(from decoder: any Decoder) throws {
        try self.init(decoder.singleValueContainer().decode(String.self))
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(self.rawValue)
    }
}

struct PlaylistID: MusicID {
    static let likedMusic: PlaylistID = "LM"
    static let episodesForLater: PlaylistID = "SE"
    static let newEpisodes: PlaylistID = "RDPN"

    let rawValue: String

    init(_ id: String) {
        self.rawValue = id.hasPrefix("VL") ? String(id.dropFirst(2)) : id
    }

    var browseID: String {
        "VL\(self.rawValue)"
    }

    var isRadio: Bool {
        self.rawValue.hasPrefix("RD") && self != .newEpisodes
    }

    var isSystemList: Bool {
        [.likedMusic, .episodesForLater, .newEpisodes].contains(self)
    }
}

struct AlbumID: MusicID {
    let rawValue: String

    init(_ id: String) {
        self.rawValue = id.hasPrefix("VLOLAK") ? String(id.dropFirst(2)) : id
    }

    var audioPlaylistID: PlaylistID? {
        self.rawValue.hasPrefix("OLAK") ? PlaylistID(self.rawValue) : nil
    }

    var isBrowsable: Bool {
        BrowseTarget(browseId: self.rawValue)?.album == self
    }

    var browseID: String {
        self.audioPlaylistID?.browseID ?? self.rawValue
    }
}

struct ChannelID: MusicID {
    let rawValue: String

    init(_ id: String) {
        self.rawValue = id.hasPrefix("MPLAUC") ? String(id.dropFirst("MPLA".count)) : id
    }

    var isChannel: Bool {
        self.rawValue.hasPrefix("UC")
    }
}
