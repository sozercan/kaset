import Foundation

@MainActor
protocol YouTubeClientProtocol: Sendable {
    func resetSessionStateForAccountSwitch()
    func getHomeBundle(forceRefresh: Bool) async throws -> YouTubeHomeBundle
    func getHomeTopicFeed(continuation: String, forceRefresh: Bool) async throws -> Page<YouTubeVideo>
    func getFeed(_ feed: YouTubeBrowseFeed, forceRefresh: Bool) async throws -> Page<YouTubeVideo>
    func getFeedContinuation(continuation: String) async throws -> Page<YouTubeVideo>
    func getShorts() async throws -> [YouTubeShort]
    func search(query: String, filter: YouTubeSearchFilter) async throws -> YouTubeSearchResponse
    func getSearchContinuation(continuation: String) async throws -> YouTubeSearchResponse
    func getWatchNext(videoId: String) async throws -> WatchNextData
    func getWatchPage(videoId: String) async throws -> YouTubeWatchPage
    func loadAskConversation(from bootstrap: YouTubeAskBootstrap) async throws -> YouTubeAskConversation
    func continueAskConversation(_ conversation: YouTubeAskConversation, selecting suggestionID: UUID) async throws -> YouTubeAskConversation
    func continueAskConversation(
        _ conversation: YouTubeAskConversation, submitting text: String, playerOffsetMilliseconds: Int64
    ) async throws -> YouTubeAskConversation
    func getComments(continuation: String) async throws -> YouTubeCommentsPage
    func postComment(text: String, createCommentParams: String) async throws
    func postCommentReply(text: String, createReplyParams: String) async throws
    func performCommentAction(_ action: String) async throws
    func getChannel(channelId: String) async throws -> YouTubeChannelDetail
    func getPlaylist(_ reference: YouTubePlaylistReference) async throws -> YouTubePlaylistDetail
    func getSubscribedChannels() async throws -> [YouTubeChannel]
    func getUserPlaylists() async throws -> [YouTubePlaylist]
    func rateVideo(videoId: String, rating: YouTubeRating) async throws
    func setSubscribed(_ subscribed: Bool, channelId: String) async throws
    func setWatchLater(_ saved: Bool, videoId: String) async throws
    func sendFeedback(token: String) async throws
    func getSearchHistory() async throws -> [YouTubeSearchQuery]
    func removeSearchHistoryEntry(query: String) async throws
}
