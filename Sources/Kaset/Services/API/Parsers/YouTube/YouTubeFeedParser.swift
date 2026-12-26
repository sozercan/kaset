import Foundation

enum YouTubeFeedParser {
    struct Collected {
        var videos: [YouTubeVideo] = []
        var shorts: [YouTubeShort] = []
        var next: String?

        var page: Page<YouTubeVideo> {
            Page(items: YouTubeFeedParser.unique(self.videos), next: self.next)
        }
    }

    static func collect(_ json: JSON) -> Collected {
        var collected = Collected()
        self.collect(json, into: &collected)
        return collected
    }

    static func continuation(_ json: JSON) -> Collected {
        var collected = Collected()
        for action in json["onResponseReceivedActions"].array {
            let append = action["appendContinuationItemsAction"]["continuationItems"]
            let items = append.exists ? append : action["reloadContinuationItemsCommand"]["continuationItems"]
            self.collect(items, into: &collected)
        }
        if collected.videos.isEmpty, collected.next == nil {
            self.collect(json, into: &collected)
        }
        return collected
    }

    static func homeBundle(_ json: JSON) -> YouTubeHomeBundle {
        let collected = self.collect(json)
        let grid = json["contents"]["twoColumnBrowseResultsRenderer"]["tabs"].array
            .lazy.map { $0["tabRenderer"]["content"]["richGridRenderer"] }.first(where: \.exists) ?? .null
        return YouTubeHomeBundle(
            feed: collected.page,
            shorts: self.unique(collected.shorts),
            chips: self.chips(grid["header"]["feedFilterChipBarRenderer"]["contents"].array),
            shelves: self.shelves(grid["contents"].array)
        )
    }

    static func search(_ json: JSON) -> YouTubeSearchResponse {
        let primary = json["contents"]["twoColumnSearchResultsRenderer"]["primaryContents"]["sectionListRenderer"]["contents"]
        let commands = json["onResponseReceivedCommands"].exists ? json["onResponseReceivedCommands"] : json["onResponseReceivedActions"]
        let sections = primary.array + commands.array.flatMap { $0["appendContinuationItemsAction"]["continuationItems"].array }
        var response = YouTubeSearchResponse()
        for section in sections {
            if section["itemSectionRenderer"]["contents"].exists {
                section["itemSectionRenderer"]["contents"].array.forEach { self.appendSearchItem($0, to: &response) }
            } else if response.next == nil {
                response.next = self.token(section["continuationItemRenderer"])
            }
        }
        return response
    }

    static func channel(_ json: JSON, channelId: String) -> YouTubeChannelDetail? {
        let metadata = json["metadata"]["channelMetadataRenderer"]
        guard let name = metadata["title"].string else { return nil }
        let handle = metadata["vanityChannelUrl"].string?.split(separator: "/").last.flatMap { $0.hasPrefix("@") ? String($0) : nil }
        let channel = YouTubeChannel(
            channelId: metadata["externalId"].string ?? channelId,
            name: name,
            handle: handle,
            subscriberCountText: self.subscriberCount(json["header"]),
            descriptionSnippet: metadata["description"].string,
            thumbnailURL: YouTubeItemParser.thumbnail(metadata["avatar"])
        )
        return YouTubeChannelDetail(channel: channel, videos: self.collect(json["contents"]).page.items)
    }

    static func playlist(_ json: JSON, reference: YouTubePlaylistReference) -> YouTubePlaylistDetail {
        let videos = self.collect(json["contents"]).page.items
        let header = json["header"]
        let title = json["microformat"]["microformatDataRenderer"]["title"].string
            ?? header.all("dynamicTextViewModel").lazy.compactMap { $0["text"]["content"].string }.first
        let playlist = YouTubePlaylist(
            source: .playlist(reference),
            title: title ?? reference.playlistId,
            videoCountText: YouTubeItemParser.text(json["sidebar"].first("playlistSidebarPrimaryInfoRenderer")?["stats"][0] ?? .null)
                ?? YouTubeItemParser.text(header["playlistHeaderRenderer"]["numVideosText"]),
            thumbnailURL: videos.first?.thumbnailURL
        )
        return YouTubePlaylistDetail(playlist: playlist, videos: videos)
    }

    static func subscribedChannels(_ json: JSON) -> [YouTubeChannel] {
        let section = json.first("guideSubscriptionsSectionRenderer") ?? .null
        let channels = section.all("guideEntryRenderer").compactMap { entry -> YouTubeChannel? in
            guard let browseId = entry["navigationEndpoint"]["browseEndpoint"]["browseId"].string, browseId.hasPrefix("UC"),
                  let name = YouTubeItemParser.text(entry["formattedTitle"])
            else { return nil }
            return YouTubeChannel(channelId: browseId, name: name, thumbnailURL: YouTubeItemParser.thumbnail(entry["thumbnail"]))
        }
        var seen = Set<String>()
        return channels.filter { seen.insert($0.channelId).inserted }
    }

    static func playlists(_ json: JSON) -> [YouTubePlaylist] {
        var seen = Set<String>()
        return self.lockups(json).compactMap(YouTubeItemParser.playlist).filter { seen.insert($0.id).inserted }
    }

    static func token(_ continuationItem: JSON) -> String? {
        continuationItem["continuationEndpoint"]["continuationCommand"]["token"].string
    }

    static func unique<Item: Identifiable>(_ items: [Item]) -> [Item] {
        var seen = Set<Item.ID>()
        return items.filter { seen.insert($0.id).inserted }
    }

    private static func subscriberCount(_ header: JSON) -> String? {
        if let count = header.first("subscriberCountText").flatMap(YouTubeItemParser.text) {
            return count
        }
        let metadata = header["pageHeaderRenderer"]["content"]["pageHeaderViewModel"]["metadata"]["contentMetadataViewModel"]
        return metadata["metadataRows"].array.last?["metadataParts"].array
            .first { $0["accessibilityLabel"].exists }?["text"]["content"].string
    }

    private static func collect(_ json: JSON, into collected: inout Collected) {
        if let item = YouTubeItemParser.feedItem(json) {
            switch item {
            case let .video(video): collected.videos.append(video)
            case let .short(short): collected.shorts.append(short)
            }
        } else if collected.next == nil, json["continuationItemRenderer"].exists {
            collected.next = self.token(json["continuationItemRenderer"])
        } else {
            let children = json.object.isEmpty ? json.array : json.object.filter { $0.key != "engagementPanels" && $0.key != "playerOverlays" }.map(\.value)
            children.forEach { self.collect($0, into: &collected) }
        }
    }

    private static func lockups(_ json: JSON) -> [JSON] {
        if json["lockupViewModel"].exists {
            return [json["lockupViewModel"]]
        }
        let children = json.object.isEmpty ? json.array : Array(json.object.values)
        return children.flatMap(self.lockups)
    }

    private static func chips(_ entries: [JSON]) -> [YouTubeHomeChip] {
        var seen = Set<String>()
        return entries.compactMap { entry in
            let chip = entry["chipCloudChipRenderer"]
            guard chip["isSelected"].bool != true,
                  let title = YouTubeItemParser.text(chip["text"]),
                  let token = chip["navigationEndpoint"]["continuationCommand"]["token"].string, !token.isEmpty,
                  seen.insert(title).inserted
            else { return nil }
            return YouTubeHomeChip(title: title, continuation: token)
        }
    }

    private static func shelves(_ entries: [JSON]) -> [YouTubeHomeSection] {
        let shelves = entries.map { $0["richSectionRenderer"]["content"]["richShelfRenderer"] }.compactMap { shelf -> (String, [YouTubeVideo])? in
            guard let title = YouTubeItemParser.text(shelf["title"]) else { return nil }
            let videos = self.collect(shelf["contents"]).page.items
            return videos.isEmpty ? nil : (title, videos)
        }
        return shelves.enumerated().map { index, shelf in
            YouTubeHomeSection(id: "shelf-\(index + 1)-\(shelf.0)", title: shelf.0, videos: shelf.1, kind: .shelf)
        }
    }

    private static func appendSearchItem(_ item: JSON, to response: inout YouTubeSearchResponse) {
        if let item = YouTubeItemParser.feedItem(item) {
            switch item {
            case let .video(video): response.videos.append(video)
            case let .short(short): response.shorts.append(short)
            }
        } else if let channel = YouTubeItemParser.channel(item["channelRenderer"]) {
            response.channels.append(channel)
        } else if let playlist = YouTubeItemParser.playlist(item["lockupViewModel"]) {
            response.playlists.append(playlist)
        }
    }
}
