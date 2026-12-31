import Foundation

enum YouTubeItemParser {
    private static let rendererKeys = [
        "videoRenderer", "gridVideoRenderer", "compactVideoRenderer", "videoCardRenderer", "playlistVideoRenderer",
    ]

    static func text(_ json: JSON) -> String? {
        json.string ?? json["simpleText"].string ?? json["content"].string ?? json.text
    }

    static func bestURL(_ sources: [JSON]) -> URL? {
        guard var url = sources.max(by: { ($0["width"].int ?? 0) < ($1["width"].int ?? 0) })?["url"].string else {
            return nil
        }
        if url.hasPrefix("//") {
            url = "https:" + url
        }
        return URL(string: url)
    }

    static func thumbnail(_ json: JSON) -> URL? {
        self.bestURL(json["thumbnails"].array)
    }

    static func firstString(in json: JSON, keys: [String], where predicate: (String) -> Bool) -> String? {
        if let match = keys.lazy.compactMap({ json[$0].string }).first(where: predicate) {
            return match
        }
        let children = json.object.isEmpty ? json.array : json.object.sorted { $0.key < $1.key }.map(\.value)
        for child in children {
            if let match = self.firstString(in: child, keys: keys, where: predicate) {
                return match
            }
        }
        return nil
    }

    static func video(_ item: JSON) -> YouTubeVideo? {
        if let key = self.rendererKeys.first(where: { item[$0].exists }) {
            return self.rendererVideo(item[key])
        }
        if item["richItemRenderer"]["content"].exists {
            return self.video(item["richItemRenderer"]["content"])
        }
        return item["lockupViewModel"].exists ? self.lockupVideo(item["lockupViewModel"]) : nil
    }

    static func short(_ lockup: JSON) -> YouTubeVideo? {
        let entityPrefix = "shorts-shelf-item-"
        let entityID = lockup["entityId"].string.flatMap { $0.hasPrefix(entityPrefix) ? String($0.dropFirst(entityPrefix.count)) : nil }
        guard let videoId = lockup["onTap"]["innertubeCommand"]["reelWatchEndpoint"]["videoId"].string ?? entityID,
              let title = self.text(lockup["overlayMetadata"]["primaryText"])
        else { return nil }
        return YouTubeVideo(
            videoId: videoId,
            title: title,
            viewCountText: self.text(lockup["overlayMetadata"]["secondaryText"]),
            thumbnailURL: self.bestURL(self.imageSources(lockup["thumbnailViewModel"])),
            isShort: true
        )
    }

    static func channel(_ renderer: JSON) -> YouTubeChannel? {
        guard let channelId = renderer["channelId"].string, let name = self.text(renderer["title"]) else { return nil }
        let fields = [self.text(renderer["subscriberCountText"]), self.text(renderer["videoCountText"])]
        return YouTubeChannel(
            channelId: channelId,
            name: name,
            handle: fields.compactMap(\.self).first { $0.hasPrefix("@") },
            subscriberCountText: fields.reversed().compactMap(\.self).first { !$0.hasPrefix("@") },
            descriptionSnippet: self.text(renderer["descriptionSnippet"]),
            thumbnailURL: self.thumbnail(renderer["thumbnail"])
        )
    }

    static func playlist(_ lockup: JSON) -> YouTubePlaylist? {
        let metadata = lockup["metadata"]["lockupMetadataViewModel"]
        guard lockup["contentType"].string == "LOCKUP_CONTENT_TYPE_PLAYLIST",
              let playlistId = lockup["contentId"].string,
              let title = metadata["title"]["content"].string
        else { return nil }
        let rows = self.metadataRows(metadata)
        return YouTubePlaylist(
            playlistId: playlistId,
            title: title,
            channelName: rows.first?.first,
            videoCountText: self.badgeText(lockup) ?? rows.joined().first { $0.localizedCaseInsensitiveContains("video") },
            thumbnailURL: self.lockupThumbnail(lockup),
            firstVideoId: self.onTap(lockup)["watchEndpoint"]["videoId"].string
        )
    }

    static func isShort(_ endpoint: JSON) -> Bool {
        endpoint["reelWatchEndpoint"].exists
            || endpoint["commandMetadata"]["webCommandMetadata"]["url"].string?.hasPrefix("/shorts/") == true
    }

    private static func rendererVideo(_ renderer: JSON) -> YouTubeVideo? {
        guard let videoId = renderer["videoId"].string, let title = self.text(renderer["title"]) else { return nil }
        let ownerRuns = renderer["ownerText"]["runs"].exists ? renderer["ownerText"]["runs"] : renderer["shortBylineText"]["runs"]
        let lengthText = self.text(renderer["lengthText"])
        let overlays = renderer["thumbnailOverlays"].array
        let liveBadge = renderer["badges"].array.contains { $0["metadataBadgeRenderer"]["style"].string == "BADGE_STYLE_TYPE_LIVE_NOW" }
        let liveOverlay = overlays.contains { $0["thumbnailOverlayTimeStatusRenderer"]["style"].string == "LIVE" }
        return YouTubeVideo(
            videoId: videoId,
            title: title,
            channelName: ownerRuns[0]["text"].string,
            channelId: ownerRuns[0]["navigationEndpoint"]["browseEndpoint"]["browseId"].string,
            lengthText: lengthText,
            viewCountText: self.text(renderer["shortViewCountText"]) ?? self.text(renderer["viewCountText"]),
            publishedText: self.text(renderer["publishedTimeText"]),
            thumbnailURL: self.thumbnail(renderer["thumbnail"]),
            isLive: liveBadge || (lengthText == nil && liveOverlay),
            isShort: self.isShort(renderer["navigationEndpoint"]),
            watchedPercent: self.percent(overlays.map { $0["thumbnailOverlayResumePlaybackRenderer"]["percentDurationWatched"] })
        )
    }

    private static func lockupVideo(_ lockup: JSON) -> YouTubeVideo? {
        let metadata = lockup["metadata"]["lockupMetadataViewModel"]
        guard lockup["contentType"].string == "LOCKUP_CONTENT_TYPE_VIDEO",
              let videoId = self.onTap(lockup)["watchEndpoint"]["videoId"].string ?? lockup["contentId"].string,
              let title = metadata["title"]["content"].string
        else { return nil }
        let rows = self.metadataRows(metadata)
        let stats = rows.dropFirst().first ?? []
        let badge = self.badgeText(lockup)
        let progress = self.overlays(lockup).map { $0["thumbnailBottomOverlayViewModel"]["progressBar"]["thumbnailOverlayProgressBarViewModel"]["startPercent"] }
        return YouTubeVideo(
            videoId: videoId,
            title: title,
            channelName: rows.first?.first,
            channelId: metadata.all("browseEndpoint").lazy.compactMap { $0["browseId"].string }.first { $0.hasPrefix("UC") },
            lengthText: badge.flatMap { $0.contains(":") ? $0 : nil },
            viewCountText: stats.first { $0.localizedCaseInsensitiveContains("view") }
                ?? stats.first { !$0.localizedCaseInsensitiveContains("ago") },
            publishedText: stats.first { $0.localizedCaseInsensitiveContains("ago") },
            thumbnailURL: self.lockupThumbnail(lockup),
            isLive: badge?.localizedCaseInsensitiveCompare("live") == .orderedSame,
            isShort: self.isShort(self.onTap(lockup)) || self.isPortrait(lockup),
            watchedPercent: self.percent(progress),
            feedbackActions: self.feedbackActions(metadata["menuButton"]["buttonViewModel"]["onTap"]["innertubeCommand"])
        )
    }

    private static func onTap(_ lockup: JSON) -> JSON {
        lockup["rendererContext"]["commandContext"]["onTap"]["innertubeCommand"]
    }

    private static func metadataRows(_ metadata: JSON) -> [[String]] {
        metadata["metadata"]["contentMetadataViewModel"]["metadataRows"].array.compactMap { row in
            let texts = row["metadataParts"].array.compactMap { $0["text"]["content"].string }
            return texts.isEmpty ? nil : texts
        }
    }

    private static func overlays(_ lockup: JSON) -> [JSON] {
        lockup["contentImage"]["thumbnailViewModel"]["overlays"].array
    }

    private static func badgeText(_ lockup: JSON) -> String? {
        self.overlays(lockup)
            .flatMap { $0["thumbnailBottomOverlayViewModel"]["badges"].array + $0["thumbnailOverlayBadgeViewModel"]["thumbnailBadges"].array }
            .lazy.compactMap { $0["thumbnailBadgeViewModel"]["text"].string }.first
    }

    private static func imageSources(_ viewModel: JSON) -> [JSON] {
        viewModel["image"]["sources"].exists ? viewModel["image"]["sources"].array : viewModel["thumbnailViewModel"]["image"]["sources"].array
    }

    private static func lockupThumbnail(_ lockup: JSON) -> URL? {
        let image = lockup["contentImage"]
        return self.bestURL(self.imageSources(image["thumbnailViewModel"]))
            ?? self.bestURL(self.imageSources(image["collectionThumbnailViewModel"]["primaryThumbnail"]))
    }

    private static func isPortrait(_ lockup: JSON) -> Bool {
        let source = lockup["contentImage"]["thumbnailViewModel"]["image"]["sources"][0]
        guard let width = source["width"].int, let height = source["height"].int, width > 0 else { return false }
        return height > width
    }

    private static func percent(_ candidates: [JSON]) -> Int? {
        candidates.lazy.compactMap(\.int).first { $0 > 0 }.map { min($0, 100) }
    }

    static func feedbackActions(_ command: JSON) -> [YouTubeFeedbackAction] {
        let sheet = command["showSheetCommand"]["panelLoadingStrategy"]["inlineContent"]["sheetViewModel"]
        var actions: [YouTubeFeedbackAction] = []
        for item in sheet["content"]["listViewModel"]["listItems"].array {
            guard let action = self.feedbackAction(item["listItemViewModel"]),
                  !actions.contains(where: { $0.kind == action.kind })
            else { continue }
            actions.append(action)
        }
        return actions
    }

    private static func feedbackAction(_ item: JSON) -> YouTubeFeedbackAction? {
        let kind: YouTubeFeedbackAction.Kind? = switch item["leadingImage"]["sources"][0]["clientResource"]["imageName"].string {
        case "HIDE": .notInterested
        case "REMOVE": .dontRecommendChannel
        default: nil
        }
        let endpoint = item["rendererContext"]["commandContext"]["onTap"]["innertubeCommand"]["feedbackEndpoint"]
        guard let kind,
              let title = item["title"]["content"].string, !title.isEmpty,
              let token = endpoint["feedbackToken"].string, !token.isEmpty
        else { return nil }
        let notification = endpoint["actions"].array.lazy
            .map { $0["replaceEnclosingAction"]["item"]["notificationMultiActionRenderer"] }
            .first(where: \.exists) ?? .null
        let undo = notification["buttons"].array.lazy.map { $0["buttonRenderer"] }.first { button in
            !(button["serviceEndpoint"]["undoFeedbackEndpoint"]["undoToken"].string ?? "").isEmpty
        }
        return YouTubeFeedbackAction(
            kind: kind,
            title: title,
            feedbackToken: token,
            undoToken: undo?["serviceEndpoint"]["undoFeedbackEndpoint"]["undoToken"].string,
            confirmationText: self.text(notification["responseText"]),
            undoTitle: undo.flatMap { self.text($0["text"]) }
        )
    }
}
