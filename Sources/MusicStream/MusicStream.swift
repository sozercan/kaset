import Foundation

package enum MusicStream {
    private struct PlayerRequest: Encodable {
        struct Context: Encodable {
            let client: [String: String]
        }

        let context: Context
        let videoId: String
    }

    package static func request(videoID: String) throws -> URLRequest {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            throw URLError(.badURL)
        }
        let version = "1.02"
        let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
        let client = [
            "clientName": "VISIONOS", "clientVersion": version, "deviceMake": "Apple",
            "deviceModel": "RealityDevice17,1", "osName": "visionOS", "osVersion": "26.5.23O471",
            "hl": "en", "gl": "US", "userAgent": agent,
        ]
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        request.setValue("101", forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(version, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.httpBody = try JSONEncoder().encode(PlayerRequest(context: .init(client: client), videoId: videoID))
        return request
    }
}

package extension MusicStream {
    struct Audio: Sendable {
        package let url: URL
        package let bitrate: Int
    }

    enum Failure: Error {
        case signInRequired
        case refused
        case unavailable
        case live, ads, noAAC, playerScript
    }

    private struct Response: Decodable {
        struct Playability: Decodable {
            let status: String
        }

        struct Details: Decodable {
            let videoId: String
            let isLiveContent: Bool
        }

        struct Format: Decodable {
            let mimeType: String
            let bitrate: Int?
            let url: String?
            let signatureCipher: String?
            let drmFamilies: ListPresence?
        }

        struct Streams: Decodable {
            let adaptiveFormats: [Format]
        }

        struct ListPresence: Decodable {
            let isEmpty: Bool

            init(from decoder: any Decoder) throws {
                self.isEmpty = try decoder.unkeyedContainer().isAtEnd
            }
        }

        let playabilityStatus: Playability
        let videoDetails: Details?
        let streamingData: Streams?
        let adPlacements: ListPresence?
        let playerAds: ListPresence?
    }

    static func resolve(videoID: String, low: Bool) async throws -> Audio {
        let (data, response) = try await Self.session.data(for: Self.request(videoID: videoID))
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 401 || status == 403 {
            throw Failure.refused
        }
        guard status == 200 else { throw Failure.unavailable }
        return try Self.parse(data, videoID: videoID, low: low)
    }

    internal static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 8
        return URLSession(configuration: config)
    }()

    static func parse(_ data: Data, videoID: String, low: Bool) throws -> Audio {
        let formats = try Self.candidates(data, videoID: videoID, low: low, web: false)
        guard let choice = formats.first else { throw Failure.noAAC }
        return Audio(url: choice.media.url, bitrate: choice.bitrate)
    }

    static func resolveAccount(_ data: Data, videoID: String, low: Bool, refreshing: Bool = false) async throws -> Audio {
        try await self.resolveAccount(data, videoID: videoID, low: low) { input in
            try await PlayerScript.shared.solve(input, refreshing: refreshing)
        }
    }

    internal static func resolveAccount(_ data: Data, videoID: String, low: Bool, solve: @Sendable (StreamURL.Challenge) async throws -> StreamURL.Solution) async throws -> Audio {
        let formats = try Self.candidates(data, videoID: videoID, low: low, web: true)
        guard let choice = formats.first else { throw Failure.noAAC }
        guard let challenge = choice.media.challenge else { return Audio(url: choice.media.url, bitrate: choice.bitrate) }
        do {
            let solution = try await solve(challenge)
            try Task.checkCancellation()
            return try Audio(url: choice.media.applying(solution), bitrate: choice.bitrate)
        } catch {
            try Task.checkCancellation()
            guard let direct = formats.first(where: { $0.media.challenge == nil }) else { throw error }
            return Audio(url: direct.media.url, bitrate: direct.bitrate)
        }
    }

    private static func candidates(_ data: Data, videoID: String, low: Bool, web: Bool) throws -> [(media: StreamURL, bitrate: Int)] {
        let result = try JSONDecoder().decode(Response.self, from: data)
        if result.playabilityStatus.status == "LOGIN_REQUIRED" {
            throw Failure.signInRequired
        }
        guard result.playabilityStatus.status == "OK", result.videoDetails?.videoId == videoID else { throw Failure.unavailable }
        guard result.videoDetails?.isLiveContent == false else { throw Failure.live }
        guard result.adPlacements?.isEmpty != false, result.playerAds?.isEmpty != false else { throw Failure.ads }
        guard let streams = result.streamingData else { throw Failure.unavailable }
        return streams.adaptiveFormats.compactMap { format -> (media: StreamURL, bitrate: Int)? in
            guard format.mimeType.hasPrefix("audio/mp4;"), format.mimeType.contains("mp4a"),
                  format.drmFamilies?.isEmpty != false, let bitrate = format.bitrate, bitrate > 0,
                  let media = StreamURL(direct: format.url, cipher: format.signatureCipher, web: web)
            else { return nil }
            return (media, bitrate)
        }.sorted { low ? $0.bitrate < $1.bitrate : $0.bitrate > $1.bitrate }
    }
}
