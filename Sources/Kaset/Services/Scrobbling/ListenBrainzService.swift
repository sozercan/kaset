import AppKit
import Foundation

@MainActor
@Observable
final class ListenBrainzService: TokenScrobbleServiceProtocol {
    let serviceName = "ListenBrainz"
    private(set) var authState = ScrobbleAuthState.disconnected

    private static let apiURL = URL(string: "https://api.listenbrainz.org/1")
    private static let tokenPageURL = URL(string: "https://listenbrainz.org/settings/")

    private let credentialStore: KeychainCredentialStore
    private let session: URLSession
    private var token: String?
    @ObservationIgnored private var connectionAttempt: UUID?
    @ObservationIgnored private var nextRequest = ContinuousClock.now
    private let requestInterval: Duration

    init(
        credentialStore: KeychainCredentialStore = KeychainCredentialStore(),
        session: URLSession = .shared,
        requestInterval: Duration = .seconds(1)
    ) {
        self.requestInterval = requestInterval
        self.credentialStore = credentialStore
        self.session = session
    }

    func restoreSession() {
        guard let token = self.credentialStore.value(for: .listenBrainzToken),
              let username = self.credentialStore.value(for: .listenBrainzUsername)
        else { return }
        self.token = token
        self.authState = .connected(username: username)
    }

    func authenticate() async throws {
        guard let url = Self.tokenPageURL else { throw ScrobbleError.serviceUnavailable }
        NSWorkspace.shared.open(url)
    }

    func connect(token: String) async throws {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let attempt = UUID()
        self.connectionAttempt = attempt
        self.authState = .authenticating
        do {
            let response = try await self.send("validate-token", token: token)
            guard self.connectionAttempt == attempt else { return }
            guard response["valid"].bool == true else { throw ScrobbleError.invalidCredentials }
            guard let username = response["user_name"].string else {
                throw ScrobbleError.invalidResponse("Missing username in response")
            }
            try self.credentialStore.set(token, for: .listenBrainzToken)
            try self.credentialStore.set(username, for: .listenBrainzUsername)
            self.token = token
            self.authState = .connected(username: username)
        } catch {
            guard self.connectionAttempt == attempt else { return }
            self.authState = .error(error.localizedDescription)
            throw error
        }
    }

    func disconnect() async {
        self.connectionAttempt = nil
        self.token = nil
        self.credentialStore.remove(.listenBrainzToken)
        self.credentialStore.remove(.listenBrainzUsername)
        self.authState = .disconnected
    }

    func updateNowPlaying(_ track: ScrobbleTrack) async throws {
        guard let token else { throw ScrobbleError.sessionExpired }
        try await self.submit([Self.listen(for: track, includesTimestamp: false)], type: "playing_now", token: token)
    }

    func scrobble(_ tracks: [ScrobbleTrack]) async throws -> [ScrobbleResult] {
        guard let token else { throw ScrobbleError.sessionExpired }
        guard !tracks.isEmpty else { return [] }
        do {
            let listens = tracks.map { Self.listen(for: $0, includesTimestamp: true) }
            try await self.submit(listens, type: tracks.count == 1 ? "single" : "import", token: token)
            return tracks.map { ScrobbleResult(track: $0, accepted: true) }
        } catch let rejection as Rejection {
            guard tracks.count > 1 else {
                return tracks.map { ScrobbleResult(track: $0, accepted: false, isPermanent: true, errorMessage: rejection.message) }
            }
            let middle = tracks.count / 2
            let first = try await self.scrobble(Array(tracks[..<middle]))
            let rest = Array(tracks[middle...])
            do {
                return try await first + self.scrobble(rest)
            } catch {
                return first + rest.map { ScrobbleResult(track: $0, accepted: false, errorMessage: error.localizedDescription) }
            }
        }
    }

    private struct Rejection: LocalizedError {
        let message: String

        var errorDescription: String? {
            self.message
        }
    }

    private struct Refusal: LocalizedError {
        let message: String

        var errorDescription: String? {
            self.message
        }
    }

    private func submit(_ listens: [JSON], type: String, token: String) async throws {
        do {
            _ = try await self.send("submit-listens", token: token, body: ["listen_type": .string(type), "payload": .array(listens)])
        } catch let refusal as Refusal {
            if self.token == token {
                self.token = nil
                self.authState = .error(refusal.message)
            }
            throw ScrobbleError.sessionExpired
        }
    }

    private func send(_ endpoint: String, token: String, body: JSON? = nil) async throws -> JSON {
        guard let url = Self.apiURL?.appending(path: endpoint) else { throw ScrobbleError.serviceUnavailable }
        var request = URLRequest(url: url)
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("Kaset/\(Self.version) ( https://github.com/sozercan/kaset )", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try body.data()
        }
        try await self.waitForTurn()
        let (data, response) = try await self.session.data(for: request)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        if status == 429 || http?.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" {
            let reset = http?.value(forHTTPHeaderField: "X-RateLimit-Reset-In").flatMap(Int.init) ?? 10
            self.nextRequest = max(self.nextRequest, .now + .seconds(min(max(reset, 1), 60)))
        }
        switch status {
        case 200 ..< 300: return try JSON(data: data)
        case 400: throw Rejection(message: (try? JSON(data: data))?["error"].string ?? "Bad request")
        case 401: throw Refusal(message: (try? JSON(data: data))?["error"].string ?? ScrobbleError.sessionExpired.localizedDescription)
        case 429: throw ScrobbleError.rateLimited
        case 500...: throw ScrobbleError.serviceUnavailable
        default: throw ScrobbleError.invalidResponse("ListenBrainz error \(status)")
        }
    }

    private func waitForTurn() async throws {
        let turn = max(self.nextRequest, .now)
        self.nextRequest = turn + self.requestInterval
        try await Task.sleep(until: turn)
    }

    private static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    private static func listen(for track: ScrobbleTrack, includesTimestamp: Bool) -> JSON {
        var info: [String: JSON] = [
            "media_player": "Kaset",
            "submission_client": "Kaset",
            "submission_client_version": .string(self.version),
            "music_service": "music.youtube.com",
        ]
        if let duration = track.duration, duration.isFinite, duration >= 1 {
            info["duration_ms"] = .number((duration * 1000).rounded())
        }
        var metadata: [String: JSON] = [
            "artist_name": .string(track.artist),
            "track_name": .string(track.title),
            "additional_info": .object(info),
        ]
        metadata["release_name"] = track.album.map(JSON.string)
        var listen: [String: JSON] = ["track_metadata": .object(metadata)]
        if includesTimestamp {
            listen["listened_at"] = .number(track.timestamp.timeIntervalSince1970.rounded(.down))
        }
        return .object(listen)
    }
}
