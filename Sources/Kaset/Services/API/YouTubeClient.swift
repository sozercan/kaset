import Foundation

@MainActor
final class YouTubeClient: YouTubeClientProtocol {
    private let api: YouTubeAPISession
    private let searchHistory: YouTubeSearchHistoryClient
    let ask: YouTubeAskClient

    var brandIdProvider: (() -> String?)? {
        get { self.api.brandIdProvider }
        set { self.api.brandIdProvider = newValue }
    }

    var accountCacheIdentityProvider: (() -> String?)? {
        get { self.api.accountCacheIdentityProvider }
        set { self.api.accountCacheIdentityProvider = newValue }
    }

    var askAccountBindingProvider: (() -> YouTubeAskAccountBinding?)? {
        get { self.ask.accountBindingProvider }
        set { self.ask.accountBindingProvider = newValue }
    }

    init(
        authService: AuthService,
        webKitManager: WebKitManager = .shared,
        session: URLSession? = nil,
        askFeatureEnabled: Bool = false,
        cache: APICache = .shared
    ) {
        self.api = YouTubeAPISession(
            authService: authService,
            webKitManager: webKitManager,
            session: session ?? URLSession(configuration: APISessionConfiguration.make()),
            cache: cache
        )
        self.searchHistory = YouTubeSearchHistoryClient(api: self.api)
        self.ask = YouTubeAskClient(api: self.api, isEnabled: askFeatureEnabled)
    }

    func resetSessionStateForAccountSwitch() {
        self.searchHistory.reset()
        self.ask.reset()
    }

    func getHomeBundle(forceRefresh: Bool) async throws -> YouTubeHomeBundle {
        let json = try await self.api.json("browse", body: ["browseId": "FEwhat_to_watch"], ttl: APICache.TTL.home, bypassCache: forceRefresh)
        return await Task.detached(priority: .userInitiated) { YouTubeFeedParser.homeBundle(json) }.value
    }

    func getHomeTopicFeed(continuation: String, forceRefresh: Bool) async throws -> Page<YouTubeVideo> {
        let body: JSON = ["continuation": .string(continuation)]
        return try await YouTubeFeedParser.continuation(self.api.json("browse", body: body, ttl: APICache.TTL.home, bypassCache: forceRefresh)).page
    }

    func getFeed(_ feed: YouTubeBrowseFeed, forceRefresh: Bool) async throws -> Page<YouTubeVideo> {
        let (browseId, ttl) = switch feed {
        case let .destination(destination): (destination.browseId, APICache.TTL.home)
        case .subscriptions: ("FEsubscriptions", APICache.TTL.home)
        case .history: ("FEhistory", APICache.TTL.search)
        }
        let body: JSON = ["browseId": .string(browseId)]
        return try await YouTubeFeedParser.collect(self.api.json("browse", body: body, ttl: ttl, bypassCache: forceRefresh)).page
    }

    func getFeedContinuation(continuation: String) async throws -> Page<YouTubeVideo> {
        try await YouTubeFeedParser.continuation(self.api.json("browse", body: ["continuation": .string(continuation)])).page
    }

    func getShorts() async throws -> [YouTubeShort] {
        let home = try await self.getHomeBundle(forceRefresh: false)
        guard home.shorts.isEmpty else { return home.shorts }
        var shorts: [YouTubeShort] = []
        for destination in [YouTubeDestination.news, .sports, .gaming, .learning, .live] where shorts.count < 30 {
            let body: JSON = ["browseId": .string(destination.browseId)]
            guard let json = try? await self.api.json("browse", body: body, ttl: APICache.TTL.home) else { continue }
            shorts = YouTubeFeedParser.unique(shorts + YouTubeFeedParser.collect(json).shorts)
        }
        guard shorts.isEmpty else { return Array(shorts.prefix(30)) }
        let json = try await self.api.json("search", body: ["query": "#shorts"], ttl: APICache.TTL.search)
        return YouTubeFeedParser.unique(YouTubeFeedParser.collect(json).shorts)
    }

    func search(query: String, filter: YouTubeSearchFilter) async throws -> YouTubeSearchResponse {
        var body: [String: JSON] = ["query": .string(query)]
        body["params"] = filter.params.map(JSON.string)
        return try await YouTubeFeedParser.search(self.api.json("search", body: .object(body), ttl: APICache.TTL.search))
    }

    func getSearchContinuation(continuation: String) async throws -> YouTubeSearchResponse {
        try await YouTubeFeedParser.search(self.api.json("search", body: ["continuation": .string(continuation)]))
    }

    func getWatchNext(videoId: String) async throws -> WatchNextData {
        try await WatchNextParser.parse(self.api.json("next", body: ["videoId": .string(videoId)]), videoId: videoId)
    }

    func getWatchPage(videoId: String) async throws -> YouTubeWatchPage {
        let askBinding = self.ask.binding(videoID: videoId)
        let (data, auth) = try await self.api.fetch("next", body: ["videoId": .string(videoId)])
        let watch = try await WatchNextParser.parse(YouTubeAPISession.decode(data), videoId: videoId)
        let bootstrap = try await self.ask.bootstrap(askBinding, data: data, generation: auth.generation)
        return YouTubeWatchPage(data: watch, askBootstrap: bootstrap)
    }

    func loadAskConversation(from bootstrap: YouTubeAskBootstrap) async throws -> YouTubeAskConversation {
        try await self.ask.load(bootstrap)
    }

    func continueAskConversation(_ conversation: YouTubeAskConversation, selecting suggestionID: UUID) async throws -> YouTubeAskConversation {
        try await self.ask.select(suggestionID, in: conversation)
    }

    func continueAskConversation(
        _ conversation: YouTubeAskConversation, submitting text: String, playerOffsetMilliseconds: Int64
    ) async throws -> YouTubeAskConversation {
        try await self.ask.submit(text, in: conversation, playerOffsetMilliseconds: playerOffsetMilliseconds)
    }

    func getComments(continuation: String) async throws -> YouTubeCommentsPage {
        try await YouTubeCommentsParser.parse(self.api.json("next", body: ["continuation": .string(continuation)]))
    }

    func postComment(text: String, createCommentParams: String) async throws {
        _ = try await self.api.mutate("comment/create_comment", body: ["commentText": .string(text), "createCommentParams": .string(createCommentParams)])
    }

    func postCommentReply(text: String, createReplyParams: String) async throws {
        _ = try await self.api.mutate("comment/create_comment_reply", body: ["commentText": .string(text), "createReplyParams": .string(createReplyParams)])
    }

    func performCommentAction(_ action: String) async throws {
        _ = try await self.api.mutate("comment/perform_comment_action", body: ["actions": [.string(action)]])
    }

    func getChannel(channelId: String) async throws -> YouTubeChannelDetail {
        let json = try await self.api.json("browse", body: ["browseId": .string(channelId)], ttl: APICache.TTL.artist)
        guard let detail = YouTubeFeedParser.channel(json, channelId: channelId) else {
            throw YTMusicError.parseError(message: "Could not parse channel page")
        }
        return detail
    }

    func getPlaylist(_ reference: YouTubePlaylistReference) async throws -> YouTubePlaylistDetail {
        let json = try await self.api.json("browse", body: ["browseId": .string(reference.browseId)], ttl: APICache.TTL.playlist)
        return YouTubeFeedParser.playlist(json, reference: reference)
    }

    func getSubscribedChannels() async throws -> [YouTubeChannel] {
        try await YouTubeFeedParser.subscribedChannels(self.api.json("guide", body: [:], ttl: APICache.TTL.library))
    }

    func getUserPlaylists() async throws -> [YouTubePlaylist] {
        try await YouTubeFeedParser.playlists(self.api.json("browse", body: ["browseId": "FEplaylist_aggregation"], ttl: APICache.TTL.library))
    }

    func rateVideo(videoId: String, rating: YouTubeRating) async throws {
        _ = try await self.api.mutate(rating.endpoint, body: ["target": ["videoId": .string(videoId)]])
    }

    func setSubscribed(_ subscribed: Bool, channelId: String) async throws {
        let endpoint = subscribed ? "subscription/subscribe" : "subscription/unsubscribe"
        _ = try await self.api.mutate(endpoint, body: ["channelIds": [.string(channelId)]])
    }

    func setWatchLater(_ saved: Bool, videoId: String) async throws {
        let action: JSON = saved
            ? ["addedVideoId": .string(videoId), "action": "ACTION_ADD_VIDEO"]
            : ["removedVideoId": .string(videoId), "action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID"]
        _ = try await self.api.mutate("browse/edit_playlist", body: ["playlistId": .string(YouTubePlaylistReference.watchLater.playlistId), "actions": [action]])
    }

    func sendFeedback(token: String) async throws {
        let body: JSON = ["feedbackTokens": [.string(token)], "isFeedbackTokenUnencrypted": false, "shouldMerge": false]
        let response = try await self.api.mutate("feedback", body: body)
        if response["feedbackResponses"].array.contains(where: { $0["isProcessed"].bool == false }) {
            throw YTMusicError.apiError(message: "YouTube did not process the feedback", code: nil)
        }
    }

    func getSearchHistory() async throws -> [String] {
        try await self.searchHistory.history()
    }

    func removeSearchHistoryEntry(query: String) async throws {
        try await self.searchHistory.remove(query)
    }
}
