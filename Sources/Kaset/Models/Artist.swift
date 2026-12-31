import Foundation

enum ArtistProfileKind: String, Codable, Hashable {
    case artist
    case profile
    case unknown
}

struct Artist: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    var thumbnailURL: URL?
    var subtitle: String?
    var profileKind = ArtistProfileKind.unknown

    var hasNavigableId: Bool {
        Self.isNavigableId(self.id)
    }

    var isUnresolvedPlaceholder: Bool {
        let name = self.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !self.hasNavigableId
            && (self.id == "unknown" || name.isEmpty || name.caseInsensitiveCompare("Unknown Artist") == .orderedSame)
    }

    var publicChannelId: String? {
        Self.publicChannelId(for: self.id)
    }

    static func isNavigableId(_ id: String) -> Bool {
        id.hasPrefix("UC") || id.hasPrefix("MPLAUC")
    }

    static func publicChannelId(for id: String) -> String? {
        if id.hasPrefix("UC") {
            return id
        }
        return id.hasPrefix("MPLAUC") ? String(id.dropFirst("MPLA".count)) : nil
    }

    static func inline(name: String, thumbnailURL: URL? = nil, subtitle: String? = nil, namespace: String = "artist") -> Artist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = "inline:\(namespace):\(trimmed.isEmpty ? "unknown" : trimmed)"
        return Artist(id: id, name: name, thumbnailURL: thumbnailURL, subtitle: subtitle)
    }

    static func profileKind(forPageType pageType: String?) -> ArtistProfileKind {
        switch pageType {
        case "MUSIC_PAGE_TYPE_ARTIST", "MUSIC_PAGE_TYPE_LIBRARY_ARTIST": .artist
        case "MUSIC_PAGE_TYPE_USER_CHANNEL": .profile
        default: .unknown
        }
    }
}

extension KeyedDecodingContainer {
    func decode(_: ArtistProfileKind.Type, forKey key: Key) throws -> ArtistProfileKind {
        try self.decodeIfPresent(String.self, forKey: key).flatMap(ArtistProfileKind.init(rawValue:)) ?? .unknown
    }
}
