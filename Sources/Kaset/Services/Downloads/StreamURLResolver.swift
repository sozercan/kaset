import Foundation

struct ResolvedAudioStream: Sendable {
    let url: URL
    let userAgent: String
    let mimeType: String
    let bitrate: Int?
    let contentLength: Int64?
    let durationSeconds: TimeInterval?
}

enum StreamResolutionError: LocalizedError {
    case invalidURL
    case unplayable(reason: String?)
    case noCompatibleAudioFormat
    case networkError(underlying: any Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            String(localized: "Invalid stream request URL.")
        case let .unplayable(reason):
            reason ?? String(localized: "This track is unavailable for offline download.")
        case .noCompatibleAudioFormat:
            String(localized: "No compatible M4A audio stream was found for this track.")
        case let .networkError(underlying):
            underlying.localizedDescription
        }
    }
}

protocol StreamURLResolving: Sendable {
    func resolveAudioStream(
        videoId: String,
        preferHighQuality: Bool
    ) async throws -> ResolvedAudioStream
}

struct StreamURLResolver: StreamURLResolving {
    private struct ClientProfile: Sendable {
        let clientName: String
        let clientVersion: String
        let deviceMake: String?
        let deviceModel: String
        let androidSdkVersion: Int?
        let osName: String
        let osVersion: String
        let userAgent: String
    }

    private struct AdaptiveFormat: Decodable {
        let itag: Int?
        let url: String?
        let mimeType: String?
        let bitrate: Int?
        let contentLength: String?
    }

    private struct StreamingData: Decodable {
        let adaptiveFormats: [AdaptiveFormat]?
    }

    private struct PlayabilityStatus: Decodable {
        let status: String?
        let reason: String?
    }

    private struct VideoDetails: Decodable {
        let lengthSeconds: String?
    }

    private struct PlayerResponse: Decodable {
        let playabilityStatus: PlayabilityStatus?
        let streamingData: StreamingData?
        let videoDetails: VideoDetails?
    }

    private static let playerEndpoint = "https://www.youtube.com/youtubei/v1/player?prettyPrint=false"

    private static let profiles: [ClientProfile] = [
        ClientProfile(
            clientName: "ANDROID_VR",
            clientVersion: "1.56.21",
            deviceMake: "Oculus",
            deviceModel: "Quest 3",
            androidSdkVersion: 32,
            osName: "Android",
            osVersion: "12L",
            userAgent: "com.google.android.apps.youtube.vr.oculus/1.56.21 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
        ),
        ClientProfile(
            clientName: "IOS",
            clientVersion: "19.29.1",
            deviceMake: "Apple",
            deviceModel: "iPhone16,2",
            androidSdkVersion: nil,
            osName: "iPhone",
            osVersion: "17.5.1.21F90",
            userAgent: "com.google.ios.youtube/19.29.1 (iPhone16,2; U; CPU iOS 17_5_1 like Mac OS X)"
        ),
    ]

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func resolveAudioStream(
        videoId: String,
        preferHighQuality: Bool
    ) async throws -> ResolvedAudioStream {
        var lastError: (any Error)?
        for profile in Self.profiles {
            do {
                return try await self.fetchStream(
                    videoId: videoId,
                    profile: profile,
                    preferHighQuality: preferHighQuality
                )
            } catch {
                lastError = error
            }
        }
        throw lastError ?? StreamResolutionError.noCompatibleAudioFormat
    }

    private func fetchStream(
        videoId: String,
        profile: ClientProfile,
        preferHighQuality: Bool
    ) async throws -> ResolvedAudioStream {
        guard let url = URL(string: Self.playerEndpoint) else {
            throw StreamResolutionError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(profile.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: Self.requestBody(videoId: videoId, profile: profile))

        let data: Data
        do {
            let (responseData, _) = try await self.session.data(for: request)
            data = responseData
        } catch {
            throw StreamResolutionError.networkError(underlying: error)
        }

        let decoded = try JSONDecoder().decode(PlayerResponse.self, from: data)
        if let status = decoded.playabilityStatus?.status, status != "OK" {
            throw StreamResolutionError.unplayable(reason: decoded.playabilityStatus?.reason)
        }

        let formats = decoded.streamingData?.adaptiveFormats ?? []
        let mp4AudioFormats = formats.compactMap { format -> (AdaptiveFormat, URL)? in
            guard let mime = format.mimeType, mime.hasPrefix("audio/mp4"),
                  let urlString = format.url, let streamURL = URL(string: urlString)
            else { return nil }
            return (format, streamURL)
        }

        let sorted = mp4AudioFormats.sorted { ($0.0.bitrate ?? 0) < ($1.0.bitrate ?? 0) }
        guard let chosen = preferHighQuality ? sorted.last : sorted.first else {
            throw StreamResolutionError.noCompatibleAudioFormat
        }

        let contentLength = chosen.0.contentLength.flatMap(Int64.init)
        let duration = decoded.videoDetails?.lengthSeconds.flatMap(TimeInterval.init)
        return ResolvedAudioStream(
            url: chosen.1,
            userAgent: profile.userAgent,
            mimeType: chosen.0.mimeType ?? "audio/mp4",
            bitrate: chosen.0.bitrate,
            contentLength: contentLength,
            durationSeconds: duration
        )
    }

    private static func requestBody(videoId: String, profile: ClientProfile) -> [String: Any] {
        var client: [String: Any] = [
            "clientName": profile.clientName,
            "clientVersion": profile.clientVersion,
            "deviceModel": profile.deviceModel,
            "osName": profile.osName,
            "osVersion": profile.osVersion,
            "hl": "en",
            "gl": "US",
        ]
        if let deviceMake = profile.deviceMake {
            client["deviceMake"] = deviceMake
        }
        if let androidSdkVersion = profile.androidSdkVersion {
            client["androidSdkVersion"] = androidSdkVersion
        }
        return [
            "videoId": videoId,
            "context": ["client": client],
            "contentCheckOk": true,
            "racyCheckOk": true,
        ]
    }
}
