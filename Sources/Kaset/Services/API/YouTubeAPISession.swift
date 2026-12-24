import Foundation
import YouTubeAskCore

@MainActor
final class YouTubeAPISession {
    struct Auth {
        let headers: [String: String]
        let generation: UInt64?
        var boundTo: Principal?

        var isAuthenticated: Bool {
            self.generation != nil
        }
    }

    enum Policy {
        case optional
        case required
    }

    static let origin = "https://www.youtube.com"
    private static let baseURL = "https://www.youtube.com/youtubei/v1"
    private static let cachePrefix = "yt:"
    private static let privateBrowseIds: Set<String> = ["FEsubscriptions", "FElibrary", "FEhistory", "FEplaylist_aggregation", "VLWL", "VLLL"]
    private static let privateEndpoints: Set<String> = [
        "guide", "like/like", "like/dislike", "like/removelike", "subscription/subscribe", "subscription/unsubscribe",
        "browse/edit_playlist", "comment/create_comment", "comment/create_comment_reply", "comment/perform_comment_action", "feedback",
    ]

    let authService: AuthService
    let webKitManager: WebKitManager
    let session: URLSession
    private let cache: APICache
    private var cacheWriters: [String: UUID] = [:]

    init(authService: AuthService, webKitManager: WebKitManager, session: URLSession, cache: APICache) {
        self.authService = authService
        self.webKitManager = webKitManager
        self.session = session
        self.cache = cache
    }

    func json(_ endpoint: String, body: JSON, ttl: TimeInterval? = nil, bypassCache: Bool = false) async throws -> JSON {
        let auth = try await self.auth(Self.policy(endpoint: endpoint, body: body))
        let request = try self.request(endpoint, body: body, auth: auth)
        guard let ttl, let key = self.cacheKey(request, auth: auth) else {
            return try await Self.decode(self.data(for: request, auth: auth, retry: true))
        }
        if !bypassCache, let cached = self.cache.get(key, as: Data.self) {
            return try await Self.decode(cached)
        }
        let writer = UUID()
        self.cacheWriters[key] = writer
        let requestedAt = ContinuousClock.now
        let data = try await self.data(for: request, auth: auth, retry: true)
        let json = try await Self.decode(data)
        if self.cacheWriters[key] == writer {
            self.cacheWriters[key] = nil
            self.cache.set(key, data, ttl: ttl, requestedAt: requestedAt)
        }
        return json
    }

    func fetch(_ endpoint: String, body: JSON) async throws -> (data: Data, auth: Auth) {
        let auth = try await self.auth(Self.policy(endpoint: endpoint, body: body))
        return try await (self.data(for: self.request(endpoint, body: body, auth: auth), auth: auth, retry: true), auth)
    }

    nonisolated static func decode(_ data: Data) async throws -> JSON {
        try await Task.detached(priority: .userInitiated) { try JSON(data: data) }.value
    }

    func mutate(_ endpoint: String, body: JSON) async throws -> JSON {
        let writer = try self.authService.requireChannel()
        var auth = try await self.auth(.required)
        auth.boundTo = writer
        try self.validate(auth)
        let json = try await Self.decode(self.data(for: self.request(endpoint, body: body, auth: auth), auth: auth, retry: false))
        self.invalidateCache()
        return json
    }

    func invalidateCache() {
        self.cache.invalidate(matching: Self.cachePrefix)
        self.cacheWriters = [:]
    }

    func auth(_ policy: Policy) async throws -> Auth {
        guard self.authService.hasPersonalAccount else {
            if policy == .required {
                throw YTMusicError.notAuthenticated
            }
            return Auth(headers: ["Origin": Self.origin, "Referer": Self.origin, "Content-Type": "application/json"], generation: nil)
        }
        let generation = self.authService.accountIdentityGeneration
        let material = await self.webKitManager.authMaterial(for: "youtube.com")
        try self.validate(generation)
        guard let cookie = material.cookieHeader, let sapisid = material.sapisid else {
            self.authService.sessionExpired(ifIdentityGenerationMatches: generation)
            throw YTMusicError.authExpired
        }
        let hash = InnerTubeSupport.sapisidHash(sapisid: sapisid, origin: Self.origin, timestamp: Int(Date().timeIntervalSince1970))
        return Auth(headers: [
            "Cookie": cookie,
            "Authorization": "SAPISIDHASH \(hash)",
            "Origin": Self.origin,
            "Referer": Self.origin,
            "Content-Type": "application/json",
            "X-Goog-AuthUser": "0",
            "X-Origin": Self.origin,
        ], generation: generation)
    }

    private func validate(_ auth: Auth) throws {
        try self.validate(auth.generation)
        if let principal = auth.boundTo, principal != self.authService.principal {
            throw CancellationError()
        }
    }

    func validate(_ generation: UInt64?) throws {
        guard let generation else { return }
        guard generation == self.authService.accountIdentityGeneration, self.authService.hasPersonalAccount else {
            throw CancellationError()
        }
    }

    func context(authenticated: Bool) -> JSON {
        var user: JSON = ["lockedSafetyMode": false]
        if authenticated, let brandId = self.authService.principal.channel?.brandID {
            user = ["lockedSafetyMode": false, "onBehalfOfUser": .string(brandId)]
        }
        let client: JSON = [
            "clientName": "WEB",
            "clientVersion": .string(YouTubeAskRequestProfile.productionClientVersion),
            "hl": .string(SettingsManager.shared.contentLanguage.apiLanguageCode),
            "gl": "US",
            "browserName": "Safari",
            "browserVersion": "17.0",
            "osName": "Macintosh",
            "osVersion": "10_15_7",
            "platform": "DESKTOP",
            "userAgent": .string(APISessionConfiguration.userAgent),
            "utcOffsetMinutes": .number(Double(InnerTubeSupport.utcOffsetMinutes(for: .current))),
        ]
        return ["client": client, "user": user]
    }

    func request(_ endpoint: String, body: JSON, auth: Auth) throws -> URLRequest {
        var fullBody = body.object
        fullBody["context"] = self.context(authenticated: auth.isAuthenticated)
        guard let url = URL(string: "\(Self.baseURL)/\(endpoint)?prettyPrint=false") else {
            throw YTMusicError.invalidInput("Invalid YouTube endpoint")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = auth.isAuthenticated
        auth.headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = try JSON.object(fullBody).data()
        return request
    }

    func data(for request: URLRequest, auth: Auth, retry: Bool) async throws -> Data {
        guard retry else { return try await self.send(request, auth: auth) }
        return try await RetryPolicy.default.execute { try await self.send(request, auth: auth) }
    }

    private func send(_ request: URLRequest, auth: Auth) async throws -> Data {
        try self.validate(auth)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await self.session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw YTMusicError.networkError(underlying: error)
        }
        try self.validate(auth)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200 ... 299:
            return data
        case 401, 403:
            guard let generation = auth.generation else { throw YTMusicError.notAuthenticated }
            self.authService.sessionExpired(ifIdentityGenerationMatches: generation)
            throw YTMusicError.authExpired
        case 0:
            throw YTMusicError.networkError(underlying: URLError(.badServerResponse))
        default:
            throw YTMusicError.apiError(message: "HTTP \(status)", code: status)
        }
    }

    private func cacheKey(_ request: URLRequest, auth: Auth) -> String? {
        guard let path = request.url?.lastPathComponent, let body = request.httpBody.flatMap({ String(data: $0, encoding: .utf8) }) else {
            return nil
        }
        let scope = auth.isAuthenticated ? self.authService.principal.scopeID : Principal.nobody.scopeID
        return "\(Self.cachePrefix)\(path):\(scope):\(body)"
    }

    private static func policy(endpoint: String, body: JSON) -> Policy {
        if self.privateEndpoints.contains(endpoint) {
            return .required
        }
        return endpoint == "browse" && body["browseId"].string.map(self.privateBrowseIds.contains) == true ? .required : .optional
    }
}
