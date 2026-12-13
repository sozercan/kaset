import Foundation

enum Target: Sendable {
    case music
    case youtube

    var host: String {
        self == .music ? "music.youtube.com" : "www.youtube.com"
    }

    var origin: String {
        "https://" + self.host
    }

    var clientName: String {
        self == .music ? "WEB_REMIX" : "WEB"
    }

    var fallbackClientVersion: String {
        self == .music ? "1.20231204.01.00" : "2.20250101.00.00"
    }
}

struct Settings: Sendable {
    var target = Target.music
    var guest = false
    var authUser: Int?
    var brand: String?
    var hl = "en"
    var clientVersion: String?
    var verbose = false
    var output: String?

    var credentials: Credentials? {
        self.guest ? nil : Credentials.load(self.target)
    }

    var usableCredentials: Credentials? {
        self.credentials.flatMap { $0.isUsable ? $0 : nil }
    }

    var usesDefaultAccount: Bool {
        self.authUser == nil && self.brand == nil
    }
}

enum Client: Sendable {
    case web
    case mobile(MobileProfile, MobileProfile.Auth)
}

struct InnerTube: Sendable {
    static let apiKeyVariable = "KASET_YTMUSIC_API_KEY"
    static let responseLimit = 32 * 1_048_576

    let settings: Settings
    let apiKey: String?
    let liveClientVersion: String?

    var clientVersion: String {
        self.settings.clientVersion ?? self.liveClientVersion ?? self.settings.target.fallbackClientVersion
    }

    static func connect(_ settings: Settings, cookies: [HTTPCookie] = [], needsKey: Bool = true) async throws -> InnerTube {
        guard needsKey else { return InnerTube(settings: settings, apiKey: nil, liveClientVersion: nil) }
        let override = ProcessInfo.processInfo.environment[Self.apiKeyVariable]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let override, !override.isEmpty {
            var version: String?
            if settings.clientVersion == nil {
                do {
                    let page = try await Self.webConfiguration(settings.target, cookies: cookies, timeout: 5)
                    version = (200 ... 399).contains(page.status) ? page.html.flatMap(Self.clientVersion(in:)) : nil
                } catch let error as ResponseSizeLimitError {
                    print("⚠️ Web client configuration skipped: \(error.localizedDescription)")
                } catch {}
            }
            return InnerTube(settings: settings, apiKey: override, liveClientVersion: version)
        }
        let page = try await Self.webConfiguration(settings.target, cookies: cookies, timeout: 60)
        guard (200 ... 399).contains(page.status) else {
            throw Failure("Could not load YouTube Music web client configuration")
        }
        guard let html = page.html, let key = Self.configValue("INNERTUBE_API_KEY", in: html) else {
            throw Failure("Could not resolve YouTube Music API configuration")
        }
        return InnerTube(settings: settings, apiKey: key, liveClientVersion: Self.clientVersion(in: html))
    }

    static func webConfiguration(_ target: Target, cookies: [HTTPCookie], timeout: TimeInterval) async throws -> WireResponse {
        guard let url = URL(string: target.origin) else { throw Failure("Invalid URL") }
        return try await HTTP.get(url, cookies: cookies, timeout: timeout, limit: 8 * 1_048_576)
    }

    static func clientVersion(in html: String) -> String? {
        self.configValue("INNERTUBE_CLIENT_VERSION", in: html) ?? self.configValue("INNERTUBE_CONTEXT_CLIENT_VERSION", in: html)
    }

    static func configValue(_ name: String, in html: String, pattern: String = "\"([^\"]+)\"") -> String? {
        guard let regex = try? NSRegularExpression(pattern: "\"\(name)\"\\s*:\\s*" + pattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html)
        else { return nil }
        return String(html[range])
    }

    static func endpointPath(_ endpoint: String) throws -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_/")
        let segments = endpoint.split(separator: "/", omittingEmptySubsequences: false)
        guard !endpoint.isEmpty, endpoint.count <= 160, endpoint.unicodeScalars.allSatisfy(allowed.contains),
              segments.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
        else { throw Failure("Endpoint must be a plain relative API path") }
        return endpoint
    }

    static func url(_ target: Target, _ endpoint: String, key: String?) throws -> URL {
        var components = try URLComponents(string: "\(target.origin)/youtubei/v1/\(Self.endpointPath(endpoint))")
        components?.queryItems = (key.map { [URLQueryItem(name: "key", value: $0)] } ?? []) + [URLQueryItem(name: "prettyPrint", value: "false")]
        guard let url = components?.url else { throw Failure("Invalid URL") }
        return url
    }

    static func post(_ url: URL, headers: [String: String], body: Data) async throws -> WireResponse {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.httpBody = body
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return try await HTTP.fetch(request, limit: Self.responseLimit)
    }

    struct Prepared {
        var url: URL
        var headers: [String: String]
        var body: [String: JSON]

        func data() throws -> Data {
            try JSON.object(self.body).data()
        }
    }

    func prepare(_ endpoint: String, _ body: [String: JSON], auth: Credentials?, client: Client = .web) throws -> Prepared {
        let target = self.settings.target
        var headers = ["Content-Type": "application/json", "User-Agent": HTTP.userAgent, "Origin": target.origin, "Referer": target.origin + "/"]
        if let auth, let authorization = auth.authorization(allProofs: false), let cookie = auth.cookieHeader {
            headers["Cookie"] = cookie
            headers["Authorization"] = authorization
            headers["X-Goog-AuthUser"] = String(self.settings.authUser ?? 0)
            headers["X-Origin"] = target.origin
            headers["X-Goog-PageId"] = self.settings.brand
        }
        var user: [String: JSON] = ["lockedSafetyMode": false]
        if let brand = self.settings.brand, ProcessInfo.processInfo.environment["KASET_PROBE_NO_OBOU"] != "1" {
            user["onBehalfOfUser"] = .string(brand)
        }
        var clientContext: JSON = [
            "clientName": .string(target.clientName), "clientVersion": .string(self.clientVersion), "hl": .string(self.settings.hl),
            "gl": "US", "browserName": "Safari", "browserVersion": "17.0", "osName": "Macintosh", "osVersion": "10_15_7", "platform": "DESKTOP",
        ]
        if case let .mobile(profile, mobileAuth) = client {
            profile.apply(to: &headers, auth: mobileAuth, cookieHeader: auth?.cookieHeader)
            clientContext = profile.context(language: self.settings.hl)
        }
        var fullBody = body
        fullBody["context"] = ["client": clientContext, "user": .object(user)]
        return try Prepared(url: Self.url(target, endpoint, key: self.apiKey), headers: headers, body: fullBody)
    }

    func send(_ endpoint: String, _ body: [String: JSON], auth: Credentials?, client: Client = .web) async throws -> WireResponse {
        let prepared = try self.prepare(endpoint, body, auth: auth, client: client)
        return try await Self.post(prepared.url, headers: prepared.headers, body: prepared.data())
    }

    func json(_ endpoint: String, _ body: [String: JSON], auth: Credentials?) async throws -> (json: JSON, status: Int) {
        let response = try await self.send(endpoint, body, auth: auth)
        let json = try JSON(data: response.data)
        guard case .object = json else {
            throw Failure("Non-object JSON or streaming response; use wire-action for a safe structural audit")
        }
        return (json, response.status)
    }
}
