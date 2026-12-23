import Foundation

enum PlaylistMenuParser {
    private static let optionKeys = ["playlistAddToOptionRenderer", "addToPlaylistItemRenderer", "musicResponsiveListItemRenderer", "musicTwoRowItemRenderer"]
    private static let titleKeys = ["title", "text", "label", "primaryText", "header"]

    static func parseAddToPlaylistMenu(_ json: JSON) -> AddToPlaylistMenu {
        let renderer = json.first("addToPlaylistRenderer") ?? json
        var seen = Set<PlaylistID>()
        let options = Self.options(renderer).filter { seen.insert($0.playlistId).inserted }
        return AddToPlaylistMenu(title: renderer["title"].displayText, options: options, canCreatePlaylist: !renderer.all("createPlaylistEndpoint").isEmpty)
    }

    static func parseCreatedPlaylistId(_ json: JSON) -> PlaylistID? {
        let actions = json["actions"].array
        let candidates = [json["playlistId"]]
            + actions.map { $0["addToToastAction", "item", "notificationTextRenderer", "navigationEndpoint", "browseEndpoint", "playlistId"] }
            + actions.map { $0["navigationEndpoint", "browseEndpoint", "playlistId"] }
            + [json["command", "browseEndpoint", "playlistId"], json["command", "playlistId"]]
        return candidates.lazy.compactMap { Self.trimmedId($0.string).map(PlaylistID.init) }.first ?? Self.playlistId(json)
    }

    private static func options(_ node: JSON) -> [AddToPlaylistOption] {
        let own = Self.optionKeys.compactMap { key in node[key].object.isEmpty ? nil : Self.option(node[key]) }
        return own + (Array(node.object.values) + node.array).flatMap(Self.options)
    }

    private static func option(_ data: JSON) -> AddToPlaylistOption? {
        guard let playlistId = Self.playlistId(data) else { return nil }
        let title = Self.titleKeys.lazy.compactMap { data[$0].displayText }.first
            ?? data["flexColumns"].firstDisplayText
            ?? data["runs"].firstDisplayText
            ?? "Unknown Playlist"
        guard title != "Create new playlist", title != "New playlist" else { return nil }
        let subtitle = data["subtitle"].displayText ?? data["secondaryText"].displayText
        return AddToPlaylistOption(
            playlistId: playlistId,
            title: title,
            subtitle: subtitle,
            thumbnailURL: data.thumbnailURL,
            isSelected: Self.isSelected(data),
            privacyStatus: Self.privacyStatus([data["privacy"].string, data["privacyStatus"].string, data["subtitle"].displayText])
        )
    }

    private static func playlistId(_ node: JSON) -> PlaylistID? {
        if let id = trimmedId(node["playlistId"].string) {
            return PlaylistID(id)
        }
        if let target = Self.trimmedId(node["browseId"].string).flatMap({ BrowseTarget(browseId: $0) }), let id = target.playlist {
            return id
        }
        return (Array(node.object.values) + node.array).lazy.compactMap(Self.playlistId).first
    }

    private static func trimmedId(_ id: String?) -> String? {
        id?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
    }

    private static func isSelected(_ data: JSON) -> Bool {
        if let selected = data["selected"].bool ?? data["isSelected"].bool ?? data["checked"].bool {
            return selected
        }
        guard let status = data["checkStatus"].string?.uppercased() else {
            return data["toggled"].bool ?? false
        }
        return !["UNCHECK", "UNSELECTED", "NOT_SELECTED"].contains(where: status.contains) && ["CHECKED", "SELECTED"].contains(where: status.contains)
    }

    private static func privacyStatus(_ texts: [String?]) -> PlaylistPrivacyStatus? {
        let text = texts.compactMap(\.self).joined(separator: " ").uppercased()
        let statuses: [(String, PlaylistPrivacyStatus)] = [("PRIVATE", .private), ("UNLISTED", .unlisted), ("PUBLIC", .public)]
        return statuses.first { text.contains($0.0) }?.1
    }
}
