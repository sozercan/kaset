import Foundation

@MainActor
final class YouTubeSearchHistoryClient {
    private struct Token {
        let value: String
        let fetchedAt: Date
        let principal: Principal
        var hasReturnedHistory = false
    }

    private let api: YouTubeAPISession
    private let session: URLSession
    private var token: Token?

    init(api: YouTubeAPISession) {
        self.api = api
        let configuration = api.session.configuration
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.session = URLSession(configuration: configuration)
    }

    func reset() {
        self.token = nil
    }

    func history() async throws -> [YouTubeSearchQuery] {
        guard self.isAvailable else { return [] }
        if let cached = self.currentToken {
            let queries = try await self.fetch(token: cached.value)
            guard queries.isEmpty, cached.hasReturnedHistory else {
                self.note(queries, token: cached.value)
                return queries
            }
            self.token = nil
        }
        let fresh = try await self.freshToken()
        let queries = try await self.fetch(token: fresh)
        self.note(queries, token: fresh)
        return queries
    }

    func remove(_ query: String) async throws {
        let principal = try self.api.authService.requireChannel()
        guard principal.channel?.isPrimary == true else { throw YTMusicError.notAuthenticated }
        let token = if let cached = self.currentToken {
            cached.value
        } else {
            try await self.freshToken()
        }
        _ = try await self.get("/complete/deleteitems", query: [("client", "youtube"), ("delq", query), ("tok", token)], as: principal)
    }

    private var isAvailable: Bool {
        self.api.authService.principal.channel?.isPrimary == true
    }

    private var currentToken: Token? {
        guard let token, token.principal == self.api.authService.principal,
              Date().timeIntervalSince(token.fetchedAt) < 600
        else { return nil }
        return token
    }

    private func note(_ queries: [YouTubeSearchQuery], token: String) {
        guard !queries.isEmpty, self.token?.value == token else { return }
        self.token?.hasReturnedHistory = true
    }

    private func freshToken() async throws -> String {
        let principal = self.api.authService.principal
        let html = try await String(data: self.get("/account", query: []), encoding: .utf8)
        guard let value = html.flatMap(YouTubeSearchHistoryParser.suggestToken(fromHTML:)) else {
            throw YTMusicError.apiError(message: "Missing search history token", code: nil)
        }
        guard principal == self.api.authService.principal else { throw CancellationError() }
        self.token = Token(value: value, fetchedAt: Date(), principal: principal)
        return value
    }

    private func fetch(token: String) async throws -> [YouTubeSearchQuery] {
        let data = try await self.get("/complete/search", query: [
            ("ds", "yt"), ("hl", SettingsManager.shared.contentLanguage.apiLanguageCode), ("client", "youtube"),
            ("gs_ri", "youtube"), ("tok", token), ("q", ""), ("cp", "0"),
        ])
        return try YouTubeSearchHistoryParser.queries(fromSuggestResponse: data)
    }

    private func get(_ path: String, query: [(String, String)], as principal: Principal? = nil) async throws -> Data {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.~"))
        let queryString = query.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&")
        guard let url = URL(string: YouTubeAPISession.origin + path + (query.isEmpty ? "" : "?" + queryString)) else {
            throw YTMusicError.invalidInput("Invalid YouTube URL")
        }
        let identity = self.api.authService.accountIdentityGeneration
        guard let cookie = await self.api.webKitManager.authMaterial(for: "youtube.com").cookieHeader else {
            throw YTMusicError.notAuthenticated
        }
        try self.api.validate(identity)
        guard principal == nil || principal == self.api.authService.principal else { throw CancellationError() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
        request.httpShouldHandleCookies = false
        request.setValue(cookie, forHTTPHeaderField: "Cookie")
        request.setValue(YouTubeAPISession.origin, forHTTPHeaderField: "Referer")
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await self.session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw YTMusicError.networkError(underlying: error)
        }
        try self.api.validate(identity)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            throw YTMusicError.authExpired
        }
        guard (200 ... 299).contains(status) else { throw YTMusicError.apiError(message: "HTTP \(status)", code: status) }
        return data
    }
}
