import Foundation

@MainActor
final class YTMusicTransport {
    struct PlaybackAccount: Hashable {
        fileprivate let identity: UInt64
        fileprivate let scope: String
    }

    private struct Credentials {
        let headers: [String: String]
        let identity: UInt64?
        let allowGuest: Bool
    }

    enum Response {
        case json(Result<JSON, any Error>)
        case status(Int)
    }

    private static let baseURL = "https://music.youtube.com/youtubei/v1"
    private static let clientVersion = "1.20231204.01.00"

    private static let authEndpoints: Set<String> = [
        "like/like", "like/dislike", "like/removelike", "feedback", "subscription/subscribe",
        "subscription/unsubscribe", "playlist/get_add_to_playlist", "browse/edit_playlist", "playlist/create",
        "playlist/delete", "account/account_menu", "account/accounts_list", "notification/get_notification_menu",
        "stats/watchtime",
    ]

    private static let authBrowseIds: Set<String> = [
        "FEmusic_liked_playlists", "FEmusic_liked_albums", "FEmusic_liked_videos", "FEmusic_history",
        "FEmusic_library_landing", "FEmusic_library_artists", "FEmusic_library_corpus_artists",
        "FEmusic_library_corpus_track_artists", "FEmusic_library_songs", "FEmusic_recently_played", "FEmusic_offline",
        "FEmusic_library_privately_owned_landing", "FEmusic_library_privately_owned_tracks",
        "FEmusic_library_privately_owned_albums", "FEmusic_library_privately_owned_artists",
        LikedMusicPlaylist.browseID, Playlist.uploadedSongsBrowseID,
    ]

    private static var baseHeaders: [String: String] {
        ["Origin": WebKitManager.origin, "Referer": WebKitManager.origin, "Content-Type": "application/json"]
    }

    let cache: APICache
    var brandIdProvider: (() -> String?)?
    var accountScopeProvider: (() -> String?)?
    var accountVerified: () -> Bool = { false }
    var adSupportedAccounts: Set<PlaybackAccount> = []
    private let authService: AuthService
    private let webKitManager: WebKitManager
    private let session: URLSession
    private let apiKeyResolver: YTMusicAPIKeyResolver

    init(
        authService: AuthService,
        webKitManager: WebKitManager,
        session: URLSession,
        apiKeyResolver: YTMusicAPIKeyResolver,
        cache: APICache
    ) {
        self.authService = authService
        self.webKitManager = webKitManager
        self.session = session
        self.apiKeyResolver = apiKeyResolver
        self.cache = cache
    }

    func request<Value: Sendable>(
        _ endpoint: String,
        _ body: JSON,
        ttl: TimeInterval? = nil,
        bypassCache: Bool = false,
        requiresAuth: Bool = false,
        allowGuest: Bool = false,
        parse: (JSON) -> Value = \JSON.self
    ) async throws -> Value {
        let requestedAt = ContinuousClock.now
        let required = requiresAuth || Self.requiresAuth(endpoint, body)
        let credentials = try await self.credentials(required: required, allowGuest: allowGuest)
        var fullBody = body.object
        fullBody["context"] = self.context(authenticated: credentials.identity != nil)
        let scope = self.cacheScope(authenticated: credentials.identity != nil)
        let key = ttl.flatMap { _ in APICache.key(endpoint: endpoint, body: .object(fullBody), scope: scope) }
            .map { Value.self == JSON.self ? $0 : "\($0):\(String(reflecting: Value.self))" }
        if let key, !bypassCache, let cached = self.cache.get(key, as: Value.self) {
            return cached
        }
        let json = try await RetryPolicy.default.execute {
            try await self.perform(endpoint, body: .object(fullBody), credentials: credentials)
        }
        let value = parse(json)
        if let key, let ttl {
            self.cache.set(key, value, ttl: ttl, requestedAt: requestedAt)
        }
        return value
    }

    var playbackAccount: PlaybackAccount? {
        guard self.authService.hasPersonalAccount, self.accountVerified() else { return nil }
        return PlaybackAccount(identity: self.authService.accountIdentityGeneration, scope: self.cacheScope(authenticated: true))
    }

    func player(videoID: String, account: PlaybackAccount, signatureTimestamp: Int) async throws -> JSON {
        try Task.checkCancellation()
        guard self.playbackAccount == account else { throw CancellationError() }
        let headers = try await self.authHeaders()
        let credentials = Credentials(headers: headers, identity: account.identity, allowGuest: false)
        let body: JSON = [
            "videoId": .string(videoID), "context": self.context(authenticated: true),
            "playbackContext": ["contentPlaybackContext": ["signatureTimestamp": .number(Double(signatureTimestamp))]],
        ]
        return try await self.perform("player", body: body, credentials: credentials, playbackAccount: account)
    }

    func ping(_ url: URL, account: PlaybackAccount) async throws {
        guard self.playbackAccount == account else { throw CancellationError() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.allHTTPHeaderFields = try await self.authHeaders()
        guard self.playbackAccount == account else { throw CancellationError() }
        switch await Self.fetch(request, session: self.session) {
        case .success(.json): return
        case .success(.status(401)), .success(.status(403)): throw YTMusicError.authExpired
        case let .success(.status(status)): throw YTMusicError.apiError(message: "HTTP \(status)", code: status)
        case let .failure(error): throw YTMusicError.networkError(underlying: error)
        }
    }

    func cacheScope(authenticated: Bool) -> String {
        guard authenticated else { return "guest" }
        if let scope = self.accountScopeProvider?(), !scope.isEmpty {
            return scope
        }
        return self.brandIdProvider?()?.nonEmpty ?? "primary"
    }

    private static func requiresAuth(_ endpoint: String, _ body: JSON) -> Bool {
        if self.authEndpoints.contains(endpoint) {
            return true
        }
        guard endpoint == "browse", let browseId = body["browseId"].string else { return false }
        return Self.authBrowseIds.contains(browseId) || browseId.hasPrefix("MPLAUC")
    }

    private func canAuthenticate(allowGuest: Bool) -> Bool {
        self.authService.hasPersonalAccount
            || (allowGuest && self.authService.state.isLoggedIn && self.authService.isGuestModeEnabled)
    }

    private func validate(_ identity: UInt64?, allowGuest: Bool) throws {
        guard let identity else { return }
        guard identity == self.authService.accountIdentityGeneration, self.canAuthenticate(allowGuest: allowGuest) else {
            throw CancellationError()
        }
    }

    private func credentials(required: Bool, allowGuest: Bool) async throws -> Credentials {
        guard self.canAuthenticate(allowGuest: allowGuest) else {
            if required {
                throw YTMusicError.notAuthenticated
            }
            return Credentials(headers: Self.baseHeaders, identity: nil, allowGuest: false)
        }
        let identity = self.authService.accountIdentityGeneration
        do {
            let headers = try await self.authHeaders()
            try self.validate(identity, allowGuest: allowGuest)
            return Credentials(headers: headers, identity: identity, allowGuest: allowGuest)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try self.validate(identity, allowGuest: allowGuest)
            self.authService.sessionExpired(ifIdentityGenerationMatches: identity)
            throw YTMusicError.authExpired
        }
    }

    private func authHeaders() async throws -> [String: String] {
        let material = await self.webKitManager.authMaterial(for: "youtube.com")
        guard let cookie = material.cookieHeader else { throw YTMusicError.notAuthenticated }
        guard let sapisid = material.sapisid else { throw YTMusicError.authExpired }
        let origin = WebKitManager.origin
        let timestamp = Int(Date().timeIntervalSince1970)
        let hash = InnerTubeSupport.sapisidHash(sapisid: sapisid, origin: origin, timestamp: timestamp)
        let auth = ["Cookie": cookie, "Authorization": "SAPISIDHASH \(hash)", "X-Goog-AuthUser": "0", "X-Origin": origin]
        return Self.baseHeaders.merging(auth) { $1 }
    }

    private func context(authenticated: Bool) -> JSON {
        var user: [String: JSON] = ["lockedSafetyMode": false]
        if authenticated, let brandId = self.brandIdProvider?() {
            user["onBehalfOfUser"] = .string(brandId)
        }
        let client: JSON = [
            "clientName": "WEB_REMIX",
            "clientVersion": .string(Self.clientVersion),
            "hl": .string(SettingsManager.shared.contentLanguage.apiLanguageCode),
            "gl": "US",
            "experimentIds": [],
            "experimentsToken": "",
            "browserName": "Safari",
            "browserVersion": "17.0",
            "osName": "Macintosh",
            "osVersion": "10_15_7",
            "platform": "DESKTOP",
            "userAgent": .string(APISessionConfiguration.userAgent),
            "utcOffsetMinutes": .number(Double(InnerTubeSupport.utcOffsetMinutes(for: .current))),
        ]
        return ["client": client, "user": .object(user)]
    }

    private func perform(_ endpoint: String, body: JSON, credentials: Credentials, playbackAccount: PlaybackAccount? = nil) async throws -> JSON {
        func validateRequest() throws {
            try self.validate(credentials.identity, allowGuest: credentials.allowGuest)
            if let playbackAccount {
                try Task.checkCancellation()
                guard self.playbackAccount == playbackAccount else { throw CancellationError() }
            }
        }
        try validateRequest()
        let apiKey = try await self.apiKeyResolver.resolve()
        try validateRequest()
        var components = URLComponents(string: "\(Self.baseURL)/\(endpoint)")
        components?.queryItems = [URLQueryItem(name: "key", value: apiKey), URLQueryItem(name: "prettyPrint", value: "false")]
        guard let url = components?.url else {
            throw YTMusicError.unknown(message: "Invalid API URL for endpoint: \(endpoint)")
        }
        var request = URLRequest(url: url)
        if playbackAccount != nil {
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 6
        }
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = credentials.identity != nil
        request.allHTTPHeaderFields = credentials.headers
        request.httpBody = try body.data()
        let result = await Self.fetch(request, session: self.session)
        try validateRequest()
        return try self.decode(result, identity: credentials.identity, expiresSession: playbackAccount == nil)
    }

    private func decode(_ result: Result<Response, any Error>, identity: UInt64?, expiresSession: Bool) throws -> JSON {
        switch result {
        case let .failure(error as URLError) where error.code == .cancelled:
            throw CancellationError()
        case .failure(is CancellationError):
            throw CancellationError()
        case let .failure(error):
            throw YTMusicError.networkError(underlying: error)
        case let .success(.status(status)) where status == 401 || status == 403:
            guard let identity else { throw YTMusicError.notAuthenticated }
            if expiresSession {
                self.authService.sessionExpired(ifIdentityGenerationMatches: identity)
            }
            throw YTMusicError.authExpired
        case let .success(.status(status)):
            throw YTMusicError.apiError(message: "HTTP \(status)", code: status)
        case let .success(.json(json)):
            guard case .object = try json.get() else {
                throw YTMusicError.parseError(message: "Response is not a JSON object")
            }
            return try json.get()
        }
    }

    nonisolated static func fetch(_ request: URLRequest, session: URLSession) async -> Result<Response, any Error> {
        do {
            let (data, response) = try await session.data(for: request)
            guard let status = (response as? HTTPURLResponse)?.statusCode else {
                return .failure(URLError(.badServerResponse))
            }
            return (200 ... 299).contains(status) ? .success(.json(Result { try JSON(data: data) })) : .success(.status(status))
        } catch {
            return .failure(error)
        }
    }
}
