import Foundation

enum YouTubeFeedParser {
    struct Collected {
        var videos: [YouTubeVideo] = []
        var shorts: [YouTubeVideo] = []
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
            collected.next = collected.next ?? self.listToken(items)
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
        var unique = YouTubeSearchResponse.empty
        unique.append(response)
        return unique
    }

    static func channel(_ json: JSON, channelId: String) -> YouTubeChannelDetail? {
        let metadata = json["metadata"]["channelMetadataRenderer"]
        guard let name = metadata["title"].string else { return nil }
        let handle = metadata["vanityChannelUrl"].string?.split(separator: "/").last.flatMap { $0.hasPrefix("@") ? String($0) : nil }
        let channel = YouTubeChannel(
            channelId: metadata["externalId"].string ?? channelId,
            name: name,
            handle: handle,
            subscriberCountText: YouTubeItemParser.firstString(in: json["header"], keys: ["content", "simpleText", "text"]) {
                $0.localizedCaseInsensitiveContains("subscriber")
            },
            descriptionSnippet: metadata["description"].string,
            thumbnailURL: YouTubeItemParser.thumbnail(metadata["avatar"])
        )
        return YouTubeChannelDetail(channel: channel, videos: self.collect(json["contents"]).page.items)
    }

    static func playlist(_ json: JSON, playlistId: String) -> YouTubePlaylistDetail {
        let videos = self.collect(json["contents"]).page.items
        let header = json["header"]
        let title = json["microformat"]["microformatDataRenderer"]["title"].string
            ?? header.all("dynamicTextViewModel").lazy.compactMap { $0["text"]["content"].string }.first
        let playlist = YouTubePlaylist(
            playlistId: playlistId,
            title: title ?? playlistId,
            videoCountText: YouTubeItemParser.firstString(in: header, keys: ["content", "simpleText"]) {
                $0.localizedCaseInsensitiveContains("video")
            },
            thumbnailURL: videos.first?.thumbnailURL,
            firstVideoId: videos.first?.videoId
        )
        let next = json["contents"].all("itemSectionRenderer").lazy.compactMap { self.listToken($0["contents"]) }.first
        return YouTubePlaylistDetail(playlist: playlist, videos: videos, next: next)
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
        return self.lockups(json).compactMap(YouTubeItemParser.playlist).filter { seen.insert($0.playlistId).inserted }
    }

    static func token(_ continuationItem: JSON) -> String? {
        continuationItem["continuationEndpoint"]["continuationCommand"]["token"].string
    }

    static func unique(_ videos: [YouTubeVideo]) -> [YouTubeVideo] {
        var seen = Set<String>()
        return videos.filter { seen.insert($0.videoId).inserted }
    }

    private static func listToken(_ items: JSON) -> String? {
        items.array.lazy.compactMap {
            $0["continuationItemViewModel", "continuationCommand", "innertubeCommand", "continuationCommand", "token"].string
        }.first
    }

    private static func collect(_ json: JSON, into collected: inout Collected) {
        if json["shortsLockupViewModel"].exists {
            YouTubeItemParser.short(json["shortsLockupViewModel"]).map { collected.shorts.append($0) }
        } else if let video = YouTubeItemParser.video(json) {
            if video.isShort {
                collected.shorts.append(video)
            } else {
                collected.videos.append(video)
            }
        } else if collected.next == nil, json["continuationItemRenderer"].exists {
            collected.next = self.token(json["continuationItemRenderer"])
        } else {
            let content = json.object.filter { !["engagementPanels", "panels", "playerOverlays"].contains($0.key) }
            (json.object.isEmpty ? json : .object(content)).children.forEach { self.collect($0, into: &collected) }
        }
    }

    private static func lockups(_ json: JSON) -> [JSON] {
        if json["lockupViewModel"].exists {
            return [json["lockupViewModel"]]
        }
        return json.children.flatMap(self.lockups)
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
        if let video = YouTubeItemParser.video(item) {
            response.videos.append(video)
        } else if let channel = YouTubeItemParser.channel(item["channelRenderer"]) {
            response.channels.append(channel)
        } else if let playlist = YouTubeItemParser.playlist(item["lockupViewModel"]) {
            response.playlists.append(playlist)
        }
    }
}
