import Foundation

struct Failure: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        self.errorDescription = message
    }
}

struct ResponseSizeLimitError: LocalizedError {
    let maximumBytes: Int

    var errorDescription: String? {
        "Response exceeds the configured \(self.maximumBytes / 1_048_576) MiB limit"
    }
}

struct WireResponse: Sendable {
    let data: Data
    let status: Int
    let contentType: String?
    let url: URL?

    var succeeded: Bool {
        HTTP.isSuccess(self.status)
    }

    var mediaType: String? {
        self.contentType?.split(separator: ";", maxSplits: 1).first.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
    }

    var html: String? {
        String(data: self.data, encoding: .utf8)
    }
}

enum HTTP {
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    enum Redirects {
        case sameOrigin
        case follow
    }

    static func isSuccess(_ status: Int) -> Bool {
        (200 ... 299).contains(status)
    }

    static func icon(_ status: Int) -> String {
        self.isSuccess(status) ? "✅" : "❌"
    }

    static func get(
        _ url: URL, cookies: [HTTPCookie] = [], timeout: TimeInterval = 60,
        limit: Int = 24 * 1_048_576, redirects: Redirects = .sameOrigin
    ) async throws -> WireResponse {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        return try await self.fetch(request, cookies: cookies, limit: limit, redirects: redirects)
    }

    static func fetch(
        _ request: URLRequest, cookies: [HTTPCookie] = [], limit: Int, redirects: Redirects = .sameOrigin
    ) async throws -> WireResponse {
        let configuration = URLSessionConfiguration.ephemeral
        if !cookies.isEmpty {
            let storage = HTTPCookieStorage()
            cookies.forEach(storage.setCookie)
            configuration.httpCookieStorage = storage
            configuration.httpShouldSetCookies = true
            configuration.httpCookieAcceptPolicy = .always
        }
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let delegate = redirects == .sameOrigin ? request.url.map(SameOriginRedirects.init) : nil
        let (bytes, response) = try await session.bytes(for: request, delegate: delegate)
        guard let http = response as? HTTPURLResponse else { throw Failure("Invalid response") }
        guard http.expectedContentLength <= Int64(limit) else { throw ResponseSizeLimitError(maximumBytes: limit) }
        var data = Data(capacity: min(max(0, Int(http.expectedContentLength)), limit))
        for try await byte in bytes {
            guard data.count < limit else { throw ResponseSizeLimitError(maximumBytes: limit) }
            data.append(byte)
        }
        return WireResponse(data: data, status: http.statusCode, contentType: http.value(forHTTPHeaderField: "Content-Type"), url: http.url)
    }

    static func sameOrigin(_ lhs: URL?, _ rhs: URL?) -> Bool {
        guard let lhs, let rhs, lhs.scheme != nil, lhs.host != nil else { return false }
        return lhs.scheme?.lowercased() == rhs.scheme?.lowercased() && lhs.host?.lowercased() == rhs.host?.lowercased()
            && self.port(lhs) == self.port(rhs)
    }

    private static func port(_ url: URL) -> Int? {
        url.port ?? ["https": 443, "http": 80][url.scheme?.lowercased() ?? ""]
    }
}

private final class SameOriginRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    let origin: URL

    init(_ origin: URL) {
        self.origin = origin
    }

    func urlSession(
        _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        HTTP.sameOrigin(request.url, self.origin) ? request : nil
    }
}
