import Foundation

enum WatchNextParser {
    static func parse(_ json: JSON, videoId: String) -> WatchNextData {
        let results = json["contents"]["twoColumnWatchNextResults"]
        let contents = results["results"]["results"]["contents"].array
        let primary = contents.lazy.map { $0["videoPrimaryInfoRenderer"] }.first(where: \.exists) ?? .null
        let secondary = contents.lazy.map { $0["videoSecondaryInfoRenderer"] }.first(where: \.exists) ?? .null
        let secondaryDescription = secondary["attributedDescription"]["content"].string.flatMap(self.nonBlank)
        return WatchNextData(
            videoTitle: YouTubeItemParser.text(primary["title"]),
            viewCountText: YouTubeItemParser.text(primary["viewCount"]["videoViewCountRenderer"]["viewCount"]),
            publishedText: YouTubeItemParser.text(primary["relativeDateText"]),
            channel: self.channel(secondary["owner"]["videoOwnerRenderer"]),
            related: YouTubeFeedParser.collect(results["secondaryResults"]).page.items,
            chapters: self.chapters(json, videoId: videoId),
            descriptionText: self.description(json["engagementPanels"]) ?? secondaryDescription,
            isSubscribed: secondary["subscribeButton"]["subscribeButtonRenderer"]["subscribed"].bool ?? false,
            rating: self.rating(primary["videoActions"]),
            commentsContinuation: json.all("itemSectionRenderer")
                .first { $0["sectionIdentifier"].string == "comment-item-section" }
                .flatMap { $0.all("continuationCommand").lazy.compactMap { $0["token"].string }.first }
        )
    }

    private static func rating(_ actions: JSON) -> YouTubeRating? {
        YouTubeRating(likeStatus: actions.first("likeStatusEntity")?["likeStatus"].string)
    }

    static func chapters(_ json: JSON, videoId: String) -> [YouTubeChapter] {
        let canonical = self.deduplicated(json.all("chapterRenderer").compactMap { renderer -> YouTubeChapter? in
            guard let title = YouTubeItemParser.text(renderer["title"]), let start = renderer["timeRangeStartMillis"].int else { return nil }
            return YouTubeChapter(videoId: videoId, title: title, startTime: TimeInterval(start) / 1000, thumbnailURL: YouTubeItemParser.thumbnail(renderer["thumbnail"]))
        })
        let markers = self.deduplicated(json.all("macroMarkersListItemRenderer").compactMap { self.marker($0, videoId: videoId) })
        guard !canonical.isEmpty else { return YouTubeChapter.timeline(markers) }
        let bounds = Dictionary(markers.compactMap { marker in marker.endTime.map { (marker.id, $0) } }) { first, _ in first }
        return YouTubeChapter.timeline(canonical.map { chapter in
            var chapter = chapter
            chapter.endTime = bounds[chapter.id]
            return chapter
        })
    }

    private static func marker(_ renderer: JSON, videoId: String) -> YouTubeChapter? {
        guard let title = YouTubeItemParser.text(renderer["title"]) else { return nil }
        let repeatCommand = renderer["repeatButton"].first("repeatChapterCommand") ?? .null
        let watch = renderer["onTap"]["watchEndpoint"]
        if let endpointVideoId = watch["videoId"].string, endpointVideoId != videoId {
            return nil
        }
        let timeText = YouTubeItemParser.text(renderer["timeDescription"])
        guard let start = repeatCommand["startTimeMs"].int ?? watch["startTimeSeconds"].int.map({ $0 * 1000 }) ?? timeText.flatMap(self.milliseconds)
        else { return nil }
        return YouTubeChapter(
            videoId: videoId,
            title: title,
            startTime: TimeInterval(start) / 1000,
            endTime: repeatCommand["endTimeMs"].int.map { TimeInterval($0) / 1000 },
            timeText: timeText,
            thumbnailURL: YouTubeItemParser.thumbnail(renderer["thumbnail"])
        )
    }

    private static func milliseconds(_ text: String) -> Int? {
        let values = text.split(separator: ":").map { Int($0) }
        guard (2 ... 3).contains(values.count), values.allSatisfy({ $0 != nil }) else { return nil }
        return values.compactMap(\.self).reduce(0) { $0 * 60 + $1 } * 1000
    }

    private static func deduplicated(_ chapters: [YouTubeChapter]) -> [YouTubeChapter] {
        Array(Dictionary(chapters.map { ($0.id, $0) }) { first, second in
            var chapter = first
            chapter.endTime = first.endTime ?? second.endTime
            return chapter
        }.values)
    }

    private static func description(_ panels: JSON) -> String? {
        let attributed = panels.all("attributedDescriptionBodyText").lazy.compactMap { $0["content"].string.flatMap(self.nonBlank) }.first
        return attributed ?? panels.all("descriptionBodyText").lazy.compactMap { YouTubeItemParser.text($0).flatMap(self.nonBlank) }.first
    }

    private static func nonBlank(_ text: String) -> String? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    private static func channel(_ owner: JSON) -> YouTubeChannel? {
        let browse = owner["navigationEndpoint"]["browseEndpoint"]
        guard let name = YouTubeItemParser.text(owner["title"]), let channelId = browse["browseId"].string else { return nil }
        return YouTubeChannel(
            channelId: channelId,
            name: name,
            handle: browse["canonicalBaseUrl"].string?.split(separator: "/").last.map(String.init),
            subscriberCountText: YouTubeItemParser.text(owner["subscriberCountText"]),
            thumbnailURL: YouTubeItemParser.thumbnail(owner["thumbnail"])
        )
    }
}
