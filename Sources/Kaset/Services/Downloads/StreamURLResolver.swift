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
        let supportsAuth: Bool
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
        let formats: [AdaptiveFormat]?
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
            clientName: "IOS",
            clientVersion: "20.10.4",
            deviceMake: "Apple",
            deviceModel: "iPhone16,2",
            androidSdkVersion: nil,
            osName: "iPhone",
            osVersion: "18.3.2.22D82",
            userAgent: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X)",
            supportsAuth: false
        ),
        ClientProfile(
            clientName: "ANDROID_VR",
            clientVersion: "1.60.19",
            deviceMake: "Oculus",
            deviceModel: "Quest 3",
            androidSdkVersion: 32,
            osName: "Android",
            osVersion: "12L",
            userAgent: "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            supportsAuth: false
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
        do {
            return try await WebStreamURLResolver().resolveAudioStream(videoId: videoId)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            DiagnosticsLogger.player.info("Web stream resolution fallback to InnerTube for \(videoId): \(error.localizedDescription)")
        }

        var lastError: (any Error)?
        for profile in Self.profiles {
            do {
                return try await self.fetchStream(
                    videoId: videoId,
                    profile: profile,
                    preferHighQuality: preferHighQuality,
                    authHeaders: nil
                )
            } catch {
                lastError = error
            }
        }
        if let authHeaders = await Self.youtubeAuthHeaders() {
            for profile in Self.profiles {
                do {
                    return try await self.fetchStream(
                        videoId: videoId,
                        profile: profile,
                        preferHighQuality: preferHighQuality,
                        authHeaders: authHeaders
                    )
                } catch {
                    lastError = error
                }
            }
        }
        throw lastError ?? StreamResolutionError.noCompatibleAudioFormat
    }

    private func fetchStream(
        videoId: String,
        profile: ClientProfile,
        preferHighQuality: Bool,
        authHeaders: [String: String]?
    ) async throws -> ResolvedAudioStream {
        guard let url = URL(string: Self.playerEndpoint) else {
            throw StreamResolutionError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(profile.userAgent, forHTTPHeaderField: "User-Agent")
        if let authHeaders {
            for (header, value) in authHeaders {
                request.setValue(value, forHTTPHeaderField: header)
            }
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: Self.requestBody(videoId: videoId, profile: profile))

        let data: Data
        do {
            let (responseData, response) = try await self.session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            data = responseData
        } catch {
            throw StreamResolutionError.networkError(underlying: error)
        }

        let decoded = try JSONDecoder().decode(PlayerResponse.self, from: data)
        if let status = decoded.playabilityStatus?.status, status != "OK" {
            throw StreamResolutionError.unplayable(reason: decoded.playabilityStatus?.reason)
        }

        let adaptive = decoded.streamingData?.adaptiveFormats ?? []
        let mp4AudioFormats = adaptive.compactMap { format -> (AdaptiveFormat, URL)? in
            guard let mime = format.mimeType, mime.hasPrefix("audio/mp4"),
                  let urlString = format.url, let streamURL = URL(string: urlString)
            else { return nil }
            return (format, streamURL)
        }

        let fallbackMuxed = (decoded.streamingData?.formats ?? []).compactMap { format -> (AdaptiveFormat, URL)? in
            guard let mime = format.mimeType, mime.hasPrefix("video/mp4"),
                  let urlString = format.url, let streamURL = URL(string: urlString)
            else { return nil }
            return (format, streamURL)
        }

        let candidates = mp4AudioFormats.isEmpty ? fallbackMuxed : mp4AudioFormats
        let sorted = candidates.sorted { ($0.0.bitrate ?? 0) < ($1.0.bitrate ?? 0) }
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

    @MainActor
    private static func youtubeAuthHeaders() async -> [String: String]? {
        let material = await WebKitManager.shared.authMaterial(for: "youtube.com")
        guard let cookie = material.cookieHeader, let sapisid = material.sapisid else { return nil }
        let origin = "https://www.youtube.com"
        let timestamp = Int(Date().timeIntervalSince1970)
        let hash = InnerTubeSupport.sapisidHash(sapisid: sapisid, origin: origin, timestamp: timestamp)
        return [
            "Cookie": cookie,
            "Authorization": "SAPISIDHASH \(hash)",
            "X-Goog-AuthUser": "0",
            "X-Origin": origin,
        ]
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
