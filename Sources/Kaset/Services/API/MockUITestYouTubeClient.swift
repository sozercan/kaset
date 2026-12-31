import Foundation
import YouTubeAskCore

@MainActor
final class MockUITestYouTubeClient: YouTubeClientProtocol {
    private let isAskGeminiEligible: Bool

    init(isAskGeminiEligible: Bool = UITestConfig.environmentValue(for: UITestConfig.mockAskGeminiEnabledKey) == "true") {
        self.isAskGeminiEligible = isAskGeminiEligible
    }

    func resetSessionStateForAccountSwitch() {
        DiagnosticsLogger.api.debug("UI test YouTube session reset")
    }

    func getHomeBundle(forceRefresh _: Bool) async throws -> YouTubeHomeBundle {
        YouTubeHomeBundle(
            feed: Page(items: Self.videos),
            chips: [
                YouTubeHomeChip(title: "Gaming", continuation: "mock-chip-gaming"),
                YouTubeHomeChip(title: "Music", continuation: "mock-chip-music"),
            ],
            shelves: [YouTubeHomeSection(id: "shelf-1-Breaking news", title: "Breaking news", videos: Self.videos, kind: .shelf)]
        )
    }

    func getHomeTopicFeed(continuation _: String, forceRefresh _: Bool) async throws -> Page<YouTubeVideo> {
        Page(items: Self.videos)
    }

    func getFeed(_ feed: YouTubeBrowseFeed, forceRefresh _: Bool) async throws -> Page<YouTubeVideo> {
        Page(items: feed == .history ? Self.history : Self.videos)
    }

    func getFeedContinuation(continuation _: String) async throws -> Page<YouTubeVideo> {
        Page(items: [])
    }

    func getShorts() async throws -> [YouTubeVideo] {
        [
            YouTubeVideo(videoId: "mock-short-1", title: "Mock Short One", viewCountText: "1M views", isShort: true),
            YouTubeVideo(videoId: "mock-short-2", title: "Mock Short Two", viewCountText: "2M views", isShort: true),
        ]
    }

    func search(query _: String, filter: YouTubeSearchFilter) async throws -> YouTubeSearchResponse {
        YouTubeSearchResponse(
            videos: [.all, .videos].contains(filter) ? Self.videos : [],
            channels: [.all, .channels].contains(filter) ? [Self.channel] : [],
            playlists: [.all, .playlists].contains(filter) ? [Self.playlist] : []
        )
    }

    func getSearchContinuation(continuation _: String) async throws -> YouTubeSearchResponse {
        .empty
    }

    func getWatchNext(videoId _: String) async throws -> WatchNextData {
        WatchNextData(
            videoTitle: "Mock Video One", viewCountText: "1,234 views", publishedText: "1 day ago",
            channel: Self.channel, related: Array(Self.videos.dropFirst())
        )
    }

    func getWatchPage(videoId: String) async throws -> YouTubeWatchPage {
        let bootstrap = YouTubeAskParsedBootstrap(
            panelCommand: nil,
            freeTextCommand: Self.freeTextCommand,
            suggestions: Self.suggestions(["Explain the main idea", "List the key moments"])
        )
        return try await YouTubeWatchPage(
            data: self.getWatchNext(videoId: videoId),
            askBootstrap: self.isAskGeminiEligible ? YouTubeAskBootstrap(parsed: bootstrap, binding: Self.binding(videoId)) : nil
        )
    }

    func loadAskConversation(from bootstrap: YouTubeAskBootstrap) async throws -> YouTubeAskConversation {
        bootstrap.conversation
    }

    func continueAskConversation(_ conversation: YouTubeAskConversation, selecting _: UUID) async throws -> YouTubeAskConversation {
        self.reply(to: conversation, text: "This is a synthetic YouTube-generated response for UI tests.")
    }

    func continueAskConversation(
        _ conversation: YouTubeAskConversation, submitting _: String, playerOffsetMilliseconds _: Int64
    ) async throws -> YouTubeAskConversation {
        self.reply(to: conversation, text: "This is a synthetic free-text response for UI tests.")
    }

    func getComments(continuation _: String) async throws -> YouTubeCommentsPage {
        YouTubeCommentsPage(
            comments: [YouTubeComment(id: "mock-comment-1", author: "Mock Commenter", text: "Great video!", publishedText: "1 day ago", likeCountText: "12")],
            createCommentParams: "mock-create-params"
        )
    }

    func postComment(text _: String, createCommentParams _: String) async throws {
        try Task.checkCancellation()
    }

    func postCommentReply(text _: String, createReplyParams _: String) async throws {
        try Task.checkCancellation()
    }

    func performCommentAction(_: String) async throws {
        try Task.checkCancellation()
    }

    func getChannel(channelId: String) async throws -> YouTubeChannelDetail {
        var channel = Self.channel
        channel.channelId = channelId
        return YouTubeChannelDetail(channel: channel, videos: Self.videos)
    }

    func getPlaylist(playlistId: String) async throws -> YouTubePlaylistDetail {
        let playlist = YouTubePlaylist(playlistId: playlistId, title: "Mock Playlist", channelName: Self.channel.name, videoCountText: "3 videos")
        return YouTubePlaylistDetail(playlist: playlist, videos: Self.videos)
    }

    func getSubscribedChannels() async throws -> [YouTubeChannel] {
        [Self.channel]
    }

    func getUserPlaylists() async throws -> [YouTubePlaylist] {
        [Self.playlist]
    }

    func rateVideo(videoId _: String, rating _: YouTubeRating) async throws {
        try Task.checkCancellation()
    }

    func setSubscribed(_: Bool, channelId _: String) async throws {
        try Task.checkCancellation()
    }

    func setWatchLater(_: Bool, videoId _: String) async throws {
        try Task.checkCancellation()
    }

    func sendFeedback(token _: String) async throws {
        try Task.checkCancellation()
    }

    func getSearchHistory() async throws -> [String] {
        []
    }

    func removeSearchHistoryEntry(query _: String) async throws {
        try Task.checkCancellation()
    }

    private func reply(to conversation: YouTubeAskConversation, text: String) -> YouTubeAskConversation {
        YouTubeAskConversation(
            id: conversation.id,
            revision: conversation.revision + 1,
            messages: conversation.messages + [YouTubeAskMessage(role: .assistant, text: text)],
            suggestions: Self.suggestions(["Show another detail"]),
            freeTextCommand: self.isAskGeminiEligible ? Self.freeTextCommand : nil,
            binding: conversation.binding
        )
    }

    private static let freeTextCommand = YouTubeAskOpaqueCommand(continuation: "fixture-free-text-continuation", clickTrackingParams: "fixture-click-tracking")

    private static func suggestions(_ labels: [String]) -> [YouTubeAskParsedSuggestion] {
        labels.enumerated().map { YouTubeAskParsedSuggestion(label: $1, command: YouTubeAskOpaqueCommand("fixture-suggestion-\($0)")) }
    }

    private static func binding(_ videoID: String) -> YouTubeAskBinding {
        YouTubeAskBinding(videoID: videoID, authenticationGeneration: 0, account: YouTubeAskAccountBinding(scopeID: "fixture-scope"), session: UUID())
    }

    private static let videos = [
        YouTubeVideo(
            videoId: "mock-video-1", title: "Mock Video One", channelName: "Mock Channel", channelId: "UCmockchannel",
            lengthText: "10:00", viewCountText: "1K views", publishedText: "1 day ago"
        ),
        YouTubeVideo(
            videoId: "mock-video-2", title: "Mock Video Two", channelName: "Mock Channel", channelId: "UCmockchannel",
            lengthText: "5:30", viewCountText: "2K views", publishedText: "2 days ago"
        ),
        YouTubeVideo(
            videoId: "mock-video-3", title: "Mock Video Three", channelName: "Another Channel", channelId: "UCanotherchannel",
            lengthText: "1:02:03", viewCountText: "3K views", publishedText: "3 days ago"
        ),
    ]

    private static let history = [
        YouTubeVideo(
            videoId: "mock-history-1", title: "Mock History One", channelName: "Mock Channel", channelId: "UCmockchannel",
            lengthText: "12:00", viewCountText: "5K views", publishedText: "1 day ago", watchedPercent: 35
        ),
        YouTubeVideo(
            videoId: "mock-history-2", title: "Mock History Two", channelName: "Another Channel", channelId: "UCanotherchannel",
            lengthText: "8:20", viewCountText: "9K views", publishedText: "2 days ago", watchedPercent: 80
        ),
        YouTubeVideo(
            videoId: "mock-history-3", title: "Mock History Three", channelName: "Mock Channel", channelId: "UCmockchannel",
            lengthText: "4:10", viewCountText: "1K views", publishedText: "3 days ago", watchedPercent: 100
        ),
    ]

    private static let channel = YouTubeChannel(
        channelId: "UCmockchannel", name: "Mock Channel", handle: "@mockchannel", subscriberCountText: "10K subscribers"
    )

    private static let playlist = YouTubePlaylist(
        playlistId: "PLmockplaylist", title: "Mock Playlist", channelName: "Mock Channel", videoCountText: "3 videos", firstVideoId: "mock-video-1"
    )
}
