import Foundation

enum PlaylistParser {
    typealias LibraryContent = LibraryContentParser.LibraryContent

    private static let albumHeaderRenderers = [
        "musicResponsiveHeaderRenderer", "musicDetailHeaderRenderer", "musicImmersiveHeaderRenderer", "musicVisualHeaderRenderer",
    ]

    static func parsePlaylistWithContinuation(_ json: JSON, playlistId: String) -> PlaylistTracksResponse {
        let groups = Self.sectionGroups(json)
        let header = PlaylistHeader(json, sections: groups.flatMap(\.self))
        let tracks = groups.lazy.map { Self.tracks(sections: $0, fallbackThumbnailURL: header.thumbnailURL) }.first { !$0.isEmpty }
            ?? Self.searchTracks(json["contents"], depth: -1, fallbackThumbnailURL: header.thumbnailURL)
        let playlist = Playlist(
            id: playlistId,
            title: header.title,
            description: header.description,
            thumbnailURL: header.thumbnailURL,
            trackCount: max(header.trackCount ?? 0, tracks.count),
            author: header.author,
            canDelete: Self.canDelete(json)
        )
        let detail = PlaylistDetail(playlist: playlist, tracks: tracks, duration: header.duration, libraryTargetId: Self.libraryTargetId(json, albumId: playlistId))
        return PlaylistTracksResponse(detail: detail, continuationToken: Self.initialToken(json))
    }

    static func parsePlaylistContinuation(_ json: JSON) -> PlaylistContinuationResponse {
        let contents = json["continuationContents"]
        let shelf = [contents["musicShelfContinuation"], contents["musicPlaylistShelfContinuation"]].first { $0["contents"].exists }
        let result = shelf.map { PlaylistContinuationResponse(tracks: Self.tracks($0["contents"].array), continuationToken: Self.shelfToken($0)) }
            ?? Self.sectionListContinuation(contents["sectionListContinuation"])
        guard result.tracks.isEmpty else { return result }
        let items = json["onResponseReceivedActions"][0]["appendContinuationItemsAction", "continuationItems"].array
        return PlaylistContinuationResponse(tracks: Self.tracks(items), continuationToken: items.last?.continuationItemToken)
    }

    private static func sectionGroups(_ json: JSON) -> [[JSON]] {
        let twoColumn = json["contents", "twoColumnBrowseResultsRenderer"]
        return [json.sectionList, twoColumn["secondaryContents", "sectionListRenderer", "contents"].array, Self.firstTabSections(twoColumn)]
    }

    private static func firstTabSections(_ renderer: JSON) -> [JSON] {
        renderer["tabs"][0]["tabRenderer", "content", "sectionListRenderer", "contents"].array
    }

    private static func tracks(_ items: [JSON], fallbackThumbnailURL: URL? = nil) -> [Song] {
        items.compactMap { MusicItemParser.song(responsive: $0["musicResponsiveListItemRenderer"], fallbackThumbnailURL: fallbackThumbnailURL) }
    }

    private static func tracks(sections: [JSON], fallbackThumbnailURL: URL?) -> [Song] {
        let shelves = Self.playlistShelves(sections)
        let playlistTracks = shelves.flatMap { Self.tracks($0["contents"].array, fallbackThumbnailURL: fallbackThumbnailURL) }
        guard playlistTracks.isEmpty else { return playlistTracks }
        return Self.musicShelves(sections).flatMap { Self.tracks($0["contents"].array, fallbackThumbnailURL: fallbackThumbnailURL) }
    }

    private static func searchTracks(_ node: JSON, depth: Int, fallbackThumbnailURL: URL?) -> [Song] {
        guard depth < 10 else { return [] }
        let direct = Self.tracks(node["contents"].array, fallbackThumbnailURL: fallbackThumbnailURL)
        guard direct.isEmpty else { return direct }
        return node.object.sorted { $0.key < $1.key }.lazy.map { _, value in
            let children = value.array.isEmpty ? [value] : value.array
            return children.flatMap { Self.searchTracks($0, depth: depth + 1, fallbackThumbnailURL: fallbackThumbnailURL) }
        }.first { !$0.isEmpty } ?? []
    }

    private static func playlistShelves(_ sections: [JSON]) -> [JSON] {
        sections.map { $0["musicPlaylistShelfRenderer"] }.filter { $0["contents"].exists }
    }

    private static func musicShelves(_ sections: [JSON]) -> [JSON] {
        sections.map { $0["musicShelfRenderer"] }.filter { $0["contents"].exists && !Self.isSuggested($0) }
    }

    private static func isSuggested(_ shelf: JSON) -> Bool {
        [shelf["title"].displayText, shelf["header"].displayText, shelf["strapline"].firstDisplayText]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .contains { $0 == "suggested" || $0.contains("suggestion") }
    }

    private static func shelfToken(_ shelf: JSON) -> String? {
        shelf.nextContinuation ?? shelf["contents"].array.last?.continuationItemToken
    }

    private static func containsPlaylistShelf(_ sections: [JSON]) -> Bool {
        sections.contains { $0["musicPlaylistShelfRenderer"].exists }
    }

    private static func sectionListContinuation(_ list: JSON) -> PlaylistContinuationResponse {
        let sections = list["contents"].array
        let playlistShelves = Self.playlistShelves(sections)
        let playlistTracks = playlistShelves.flatMap { Self.tracks($0["contents"].array) }
        let shelves = playlistTracks.isEmpty ? playlistShelves + Self.musicShelves(sections) : playlistShelves
        let tracks = playlistTracks.isEmpty ? Self.musicShelves(sections).flatMap { Self.tracks($0["contents"].array) } : playlistTracks
        let token = shelves.lazy.compactMap(Self.shelfToken).first ?? (Self.containsPlaylistShelf(sections) ? nil : list.nextContinuation)
        return PlaylistContinuationResponse(tracks: tracks, continuationToken: token)
    }

    private static func initialToken(_ json: JSON) -> String? {
        let twoColumn = json["contents", "twoColumnBrowseResultsRenderer"]
        let lists = [
            json["contents", "singleColumnBrowseResultsRenderer", "tabs"][0]["tabRenderer", "content", "sectionListRenderer"],
            twoColumn["secondaryContents", "sectionListRenderer"],
        ]
        let tabsToken = Self.firstTabSections(twoColumn).lazy.compactMap {
            $0["musicShelfRenderer"].nextContinuation ?? $0["musicPlaylistShelfRenderer"].nextContinuation
        }.first
        return lists.lazy.compactMap(Self.listToken).first ?? tabsToken
    }

    private static func listToken(_ list: JSON) -> String? {
        let sections = list["contents"].array
        let shelfToken = (Self.playlistShelves(sections) + Self.musicShelves(sections)).lazy.compactMap(Self.shelfToken).first
        return shelfToken ?? (Self.containsPlaylistShelf(sections) ? nil : list.nextContinuation)
    }

    static func canDelete(_ node: JSON) -> Bool {
        switch node {
        case let .object(object):
            object["deletePlaylistEndpoint"] != nil || object["musicEditablePlaylistDetailHeaderRenderer"] != nil || object.values.contains(where: Self.canDelete)
        case let .array(array):
            array.contains(where: Self.canDelete)
        case let .string(string):
            string.localizedCaseInsensitiveContains("playlist/delete")
        default:
            false
        }
    }

    private static func libraryTargetId(_ json: JSON, albumId: String) -> String? {
        if albumId.hasPrefix("OLAK") {
            return albumId
        }
        guard albumId.hasPrefix("MPRE") else { return nil }
        return self.albumHeaderRenderers.lazy.compactMap { json.first($0)?.albumLibraryTargetId }.first
    }
}
