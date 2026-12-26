import Foundation

enum ArtistProfileKind: String, Codable, Hashable {
    case artist
    case profile
    case unknown
}

struct Artist: Identifiable, Codable, Hashable {
    let id: ChannelID
    var name: String
    var thumbnailURL: URL?
    var subtitle: String?
    var profileKind = ArtistProfileKind.unknown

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
