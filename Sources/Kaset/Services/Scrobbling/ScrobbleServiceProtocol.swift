import Foundation

@MainActor
protocol ScrobbleServiceProtocol: Sendable {
    var serviceName: String { get }
    var authState: ScrobbleAuthState { get }

    func authenticate() async throws
    func disconnect() async
    func restoreSession()
    func updateNowPlaying(_ track: ScrobbleTrack) async throws
    func scrobble(_ tracks: [ScrobbleTrack]) async throws -> [ScrobbleResult]
}

@MainActor
protocol TokenScrobbleServiceProtocol: ScrobbleServiceProtocol {
    func connect(token: String) async throws
}

struct ScrobbleTrack: Codable, Identifiable, Equatable {
    var id = UUID()
    let title: String
    let artist: String
    var album: String?
    var duration: TimeInterval?
    var timestamp = Date()
    var videoId: String?

    init(
        title: String,
        artist: String,
        album: String? = nil,
        duration: TimeInterval? = nil,
        timestamp: Date = Date(),
        videoId: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.timestamp = timestamp
        self.videoId = videoId
    }

    init(from song: Song, timestamp: Date) {
        self.init(
            title: song.title,
            artist: song.artistsDisplay,
            album: song.album?.title,
            duration: song.duration,
            timestamp: timestamp,
            videoId: song.videoId
        )
    }
}

enum ScrobbleAuthState: Equatable {
    case disconnected
    case authenticating
    case connected(username: String)
    case error(String)

    var isConnected: Bool {
        if case .connected = self {
            return true
        }
        return false
    }
}

enum ScrobbleError: Error, LocalizedError, Equatable {
    case invalidCredentials
    case sessionExpired
    case rateLimited
    case serviceUnavailable
    case invalidResponse(String)

    var errorDescription: String? {
        switch self {
        case .invalidCredentials: "Invalid credentials. Please reconnect your account."
        case .sessionExpired: "Session expired. Please reconnect your account."
        case .rateLimited: "Rate limited. Please try again later."
        case .serviceUnavailable: "Service temporarily unavailable. Please try again later."
        case let .invalidResponse(message): "Invalid response: \(message)"
        }
    }
}

struct ScrobbleResult {
    let track: ScrobbleTrack
    let accepted: Bool
    var isPermanent = false
    var errorMessage: String?
}
