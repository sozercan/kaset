import Foundation

package enum MusicStream {
    private struct PlayerRequest: Encodable {
        struct Context: Encodable {
            let client: [String: String]
        }

        let context: Context
        let videoId: String
        let contentCheckOk = true
        let racyCheckOk = true
    }

    static let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    package static func request(videoID: String, visitor: String? = nil) throws -> URLRequest {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            throw URLError(.badURL)
        }
        let version = "1.02"
        var client = [
            "clientName": "VISIONOS", "clientVersion": version, "deviceMake": "Apple",
            "deviceModel": "RealityDevice17,1", "osName": "visionOS", "osVersion": "26.5.23O471",
            "hl": "en", "gl": "US", "userAgent": Self.agent,
        ]
        client["visitorData"] = visitor
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.agent, forHTTPHeaderField: "User-Agent")
        request.setValue("101", forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(version, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id")
        request.httpBody = try JSONEncoder().encode(PlayerRequest(context: .init(client: client), videoId: videoID))
        return request
    }

    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 8
        return URLSession(configuration: config)
    }()

    static func streamURL(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw), url.scheme == "https", url.host?.hasSuffix(".googlevideo.com") == true,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}

package extension MusicStream {
    struct Audio: Sendable, Equatable {
        package let url: URL
        package let bitrate: Int
        package let requiresAccount: Bool

        package init(url: URL, bitrate: Int, requiresAccount: Bool = false) {
            self.url = url
            self.bitrate = bitrate
            self.requiresAccount = requiresAccount
        }
    }

    enum Failure: Error {
        case signInRequired
        case refused
        case unavailable
        case live, ads, noAAC, noVideo
    }

    static func resolve(videoID: String, low: Bool) async throws -> Audio {
        try await Guest.shared.resolve(videoID: videoID, low: low)
    }

    static func resolveVideo(videoID: String) async throws -> Audio {
        try await Guest.shared.resolveVideo(videoID: videoID)
    }
}
