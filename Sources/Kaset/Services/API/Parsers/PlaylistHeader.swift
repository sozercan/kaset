import Foundation

struct PlaylistHeader {
    private static let contentKinds: Set = ["playlist", "song", "uploads"]
    private static let engagementFragments = [" views", " plays", " subscribers", "monthly audience", "episodes"]
    private static let durationUnits: Set = ["hour", "hours", "minute", "minutes", "second", "seconds"]

    let title: String?
    let description: String?
    let thumbnailURL: URL?
    let author: Artist?
    let trackCount: Int?
    let duration: String?
    let albumKind: Album.Kind?

    init(_ json: JSON, sections: [JSON]) {
        let detail = json["header", "musicDetailHeaderRenderer"]
        let immersive = json["header", "musicImmersiveHeaderRenderer"]
        let editable = json["header", "musicEditablePlaylistDetailHeaderRenderer", "header", "musicDetailHeaderRenderer"]
        let responsive = sections.lazy.map { $0["musicResponsiveHeaderRenderer"] }.first(where: \.exists) ?? .null
        let renderers = [detail, immersive, json["header", "musicVisualHeaderRenderer"], editable, responsive]
        let leading = [detail["subtitle"], detail["secondSubtitle"], immersive["subtitle"], editable["subtitle"], editable["secondSubtitle"]]
        let trailing = [responsive["subtitle"], responsive["secondSubtitle"]]
        let facepileName = responsive["facepile", "avatarStackViewModel", "text", "content"].string?.nonEmpty
        let metadata = (leading + trailing).map { $0["runs"].array.compactMap(\.trimmedText).filter { !$0.isEmpty && $0 != "•" } }
        self.title = renderers.lazy.compactMap { $0["title"].firstRunText }.first
        self.thumbnailURL = renderers.lazy.compactMap(\.thumbnailURL).first
        self.description = [detail["description"], immersive["description"], responsive["description", "musicDescriptionShelfRenderer", "description"]]
            .lazy.compactMap(\.text).first
        self.author = leading.lazy.compactMap(Self.author).first
            ?? MusicItemParser.facepileArtist(responsive)
            ?? facepileName.map { Artist.inline(name: $0, namespace: "playlist-author") }
            ?? Self.author(responsive["straplineTextOne"])
            ?? trailing.lazy.compactMap(Self.author).first
        self.trackCount = metadata.lazy.compactMap { $0.lazy.compactMap(ParsingHelpers.extractSongCount).first }.first
        self.albumKind = Album.Kind(pageType: nil, labels: metadata.flatMap(\.self))
        self.duration = metadata.lazy.compactMap { $0.last(where: Self.isDuration) }.first
    }

    private static func author(_ text: JSON) -> Artist? {
        let runs = text["runs"].array
        if let artist = MusicItemParser.firstNavigableArtist(runs), !Self.isContentKind(artist.name) {
            return artist
        }
        return runs.lazy.compactMap(\.trimmedText).first(where: Self.isAuthorCandidate).map {
            Artist.inline(name: $0, namespace: "playlist-author")
        }
    }

    private static func isContentKind(_ text: String) -> Bool {
        Album.Kind(label: text) != nil || self.contentKinds.contains(text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    private static func isAuthorCandidate(_ text: String) -> Bool {
        let lowercased = text.lowercased()
        return !text.isEmpty && text != "•" && !Self.isContentKind(text)
            && ParsingHelpers.extractSongCount(from: text) == nil
            && ParsingHelpers.parseDuration(text) == nil
            && !ParsingHelpers.isNaturalLanguageDuration(text)
            && !Self.engagementFragments.contains(where: lowercased.contains)
            && !(text.count == 4 && Int(text) != nil)
    }

    private static func isDuration(_ text: String) -> Bool {
        if ParsingHelpers.parseDuration(text) != nil || ParsingHelpers.isNaturalLanguageDuration(text) {
            return true
        }
        let words = text.lowercased().split(whereSeparator: \.isWhitespace)
        guard words.count == 2, Self.durationUnits.contains(String(words[1])) else { return false }
        let amount = words[0].hasSuffix("+") ? words[0].dropLast() : words[0]
        return amount.allSatisfy(\.isNumber)
    }
}
