import Foundation
@testable import Kaset

@MainActor
final class MockYouTubeClient: YouTubeClientProtocol {
    var error: Error?
    var errors: [String: Error] = [:]
    var gate: (@MainActor (String) async -> Void)?
    private(set) var calls: [String] = []

    var homeBundle = YouTubeHomeBundle(feed: Page(items: []))
    var topicPages: [String: Page<YouTubeVideo>] = [:]
    var feeds: [YouTubeBrowseFeed: Page<YouTubeVideo>] = [:]
    var continuations: [String: Page<YouTubeVideo>] = [:]
    var shorts: [YouTubeVideo] = []
    var searchResponse = YouTubeSearchResponse.empty
    var searchContinuations: [String: YouTubeSearchResponse] = [:]
    var watchNextData = WatchNextData.empty
    var watchPages: [YouTubeWatchPage] = []
    var askConversation: YouTubeAskConversation?
    var commentsPages: [String: YouTubeCommentsPage] = [:]
    var channelDetail: YouTubeChannelDetail?
    var playlistDetail: YouTubePlaylistDetail?
    var subscribedChannels: [YouTubeChannel] = []
    var userPlaylists: [YouTubePlaylist] = []
    var accountSearchHistory: [String] = []

    var beforeWatchNextReturn: (@Sendable (String) async -> Void)?
    var beforeWatchNextReturnByCallCount: (@Sendable (Int) async -> Void)?
    private(set) var getWatchNextCallCount = 0
    private(set) var getWatchNextCompletionCount = 0
    private(set) var requestedWatchNextVideoIds: [String] = []

    func calls(_ name: String) -> [String] {
        self.calls.filter { $0 == name || $0.hasPrefix("\(name)(") }
    }

    private func record<T>(_ name: String, _ argument: String? = nil, returning value: @autoclosure () throws -> T) async throws -> T {
        let call = argument.map { "\(name)(\($0))" } ?? name
        self.calls.append(call)
        await self.gate?(call)
        if let error = self.errors[call] ?? self.errors[name] ?? self.error {
            throw error
        }
        try Task.checkCancellation()
        return try value()
    }

    func resetSessionStateForAccountSwitch() {
        self.calls.append("reset")
    }

    func getHomeBundle(forceRefresh: Bool) async throws -> YouTubeHomeBundle {
        try await self.record("home", "\(forceRefresh)", returning: self.homeBundle)
    }

    func getHomeTopicFeed(continuation: String, forceRefresh: Bool) async throws -> Page<YouTubeVideo> {
        try await self.record("topic", "\(continuation),\(forceRefresh)", returning: self.topicPages[continuation] ?? Page(items: []))
    }

    func getFeed(_ feed: YouTubeBrowseFeed, forceRefresh: Bool) async throws -> Page<YouTubeVideo> {
        try await self.record("feed", "\(feed),\(forceRefresh)", returning: self.feeds[feed] ?? Page(items: []))
    }

    func getFeedContinuation(continuation: String) async throws -> Page<YouTubeVideo> {
        try await self.record("continuation", continuation, returning: self.continuations[continuation] ?? Page(items: []))
    }

    func getShorts() async throws -> [YouTubeVideo] {
        try await self.record("shorts", returning: self.shorts)
    }

    func search(query: String, filter: YouTubeSearchFilter) async throws -> YouTubeSearchResponse {
        try await self.record("search", "\(query),\(filter)", returning: self.searchResponse)
    }

    func getSearchContinuation(continuation: String) async throws -> YouTubeSearchResponse {
        try await self.record("searchContinuation", continuation, returning: self.searchContinuations[continuation] ?? .empty)
    }

    func getWatchNext(videoId: String) async throws -> WatchNextData {
        self.getWatchNextCallCount += 1
        self.requestedWatchNextVideoIds.append(videoId)
        if let error {
            throw error
        }
        await self.beforeWatchNextReturn?(videoId)
        await self.beforeWatchNextReturnByCallCount?(self.getWatchNextCallCount)
        try Task.checkCancellation()
        self.getWatchNextCompletionCount += 1
        return self.watchNextData
    }

    func getWatchPage(videoId: String) async throws -> YouTubeWatchPage {
        try await self.record(
            "watchPage", videoId,
            returning: self.watchPages.isEmpty ? YouTubeWatchPage(data: self.watchNextData, askBootstrap: nil) : self.watchPages.removeFirst()
        )
    }

    func loadAskConversation(from bootstrap: YouTubeAskBootstrap) async throws -> YouTubeAskConversation {
        try await self.record("askLoad", returning: self.askConversation ?? bootstrap.conversation)
    }

    func continueAskConversation(_ conversation: YouTubeAskConversation, selecting _: UUID) async throws -> YouTubeAskConversation {
        try await self.record("askSelect", returning: self.askConversation ?? conversation)
    }

    func continueAskConversation(
        _ conversation: YouTubeAskConversation, submitting text: String, playerOffsetMilliseconds: Int64
    ) async throws -> YouTubeAskConversation {
        try await self.record("askSubmit", "\(text),\(playerOffsetMilliseconds)", returning: self.askConversation ?? conversation)
    }

    func getComments(continuation: String) async throws -> YouTubeCommentsPage {
        try await self.record("comments", continuation, returning: self.commentsPages[continuation] ?? YouTubeCommentsPage())
    }

    func postComment(text: String, createCommentParams: String) async throws {
        try await self.record("postComment", "\(text),\(createCommentParams)", returning: ())
    }

    func postCommentReply(text: String, createReplyParams: String) async throws {
        try await self.record("postReply", "\(text),\(createReplyParams)", returning: ())
    }

    func performCommentAction(_ action: String) async throws {
        try await self.record("commentAction", action, returning: ())
    }

    func getChannel(channelId: String) async throws -> YouTubeChannelDetail {
        try await self.record(
            "channel", channelId,
            returning: self.channelDetail ?? YouTubeChannelDetail(channel: YouTubeChannel(channelId: channelId, name: "Channel"), videos: [])
        )
    }

    func getPlaylist(playlistId: String) async throws -> YouTubePlaylistDetail {
        try await self.record(
            "playlist", playlistId,
            returning: self.playlistDetail ?? YouTubePlaylistDetail(playlist: YouTubePlaylist(playlistId: playlistId, title: "Playlist"), videos: [])
        )
    }

    func getSubscribedChannels() async throws -> [YouTubeChannel] {
        try await self.record("subscribedChannels", returning: self.subscribedChannels)
    }

    func getUserPlaylists() async throws -> [YouTubePlaylist] {
        try await self.record("userPlaylists", returning: self.userPlaylists)
    }

    func rateVideo(videoId: String, rating: YouTubeRating) async throws {
        try await self.record("rate", "\(videoId),\(rating)", returning: ())
    }

    func setSubscribed(_ subscribed: Bool, channelId: String) async throws {
        try await self.record("subscribe", "\(subscribed),\(channelId)", returning: ())
    }

    func setWatchLater(_ saved: Bool, videoId: String) async throws {
        try await self.record("watchLater", "\(saved),\(videoId)", returning: ())
    }

    func sendFeedback(token: String) async throws {
        try await self.record("feedback", token, returning: ())
    }

    func getSearchHistory() async throws -> [YouTubeSearchQuery] {
        try await self.record("searchHistory", returning: self.accountSearchHistory.compactMap(YouTubeSearchQuery.init))
    }

    func removeSearchHistoryEntry(query: String) async throws {
        try await self.record("removeSearchHistory", query, returning: ())
    }

    nonisolated static func makeVideo(
        videoId: String = "test-video",
        title: String = "Test Video",
        channelName: String = "Test Channel",
        channelId: String = "UCtest",
        isLive: Bool = false,
        isShort: Bool = false,
        watchedPercent: Int? = nil
    ) -> YouTubeVideo {
        YouTubeVideo(
            videoId: videoId, title: title, channelName: channelName, channelId: channelId,
            lengthText: isLive ? nil : "10:00", viewCountText: "1K views", publishedText: "1 day ago",
            isLive: isLive, isShort: isShort, watchedPercent: watchedPercent
        )
    }

    nonisolated static func makeVideos(count: Int, prefix: String = "video") -> [YouTubeVideo] {
        (0 ..< count).map { self.makeVideo(videoId: "\(prefix)-\($0)", title: "Video \($0)") }
    }
}
