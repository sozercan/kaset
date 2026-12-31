import AppKit
import Foundation

@MainActor
@Observable
final class LastFMService: ScrobbleServiceProtocol {
    let serviceName = "Last.fm"
    private(set) var authState = ScrobbleAuthState.disconnected

    private let credentialStore: KeychainCredentialStore
    private let session: URLSession
    private let workerBaseURL: URL?
    private let logger = DiagnosticsLogger.scrobbling
    private var sessionKey: String?
    @ObservationIgnored private var authPollingTask: Task<Void, Never>?

    init(
        credentialStore: KeychainCredentialStore = KeychainCredentialStore(),
        workerBaseURL: URL? = nil,
        session: URLSession = .shared
    ) {
        self.credentialStore = credentialStore
        self.session = session
        let candidates = [
            ProcessInfo.processInfo.environment["KASET_LASTFM_WORKER_URL"],
            Bundle.main.object(forInfoDictionaryKey: "LastFMWorkerURL") as? String,
            "https://kaset-lastfm.sozercan.workers.dev",
        ]
        self.workerBaseURL = workerBaseURL ?? candidates.lazy.compactMap { $0.flatMap(URL.init(string:)) }.first
    }

    func restoreSession() {
        guard let key = self.credentialStore.value(for: .lastFMSessionKey),
              let username = self.credentialStore.value(for: .lastFMUsername)
        else { return }
        self.sessionKey = key
        self.authState = .connected(username: username)
    }

    func authenticate() async throws {
        self.authState = .authenticating
        do {
            guard let token = try await self.get("auth/token")["token"].string else {
                throw ScrobbleError.invalidResponse("Missing auth token in response")
            }
            guard let authURL = try await self.get("auth/url", token: token)["url"].string.flatMap(URL.init(string:)) else {
                throw ScrobbleError.invalidResponse("Missing auth URL in response")
            }
            NSWorkspace.shared.open(authURL)
            self.authPollingTask?.cancel()
            self.authPollingTask = Task { [weak self] in
                await self?.pollForSession(token: token)
            }
        } catch {
            self.authState = .error(error.localizedDescription)
            throw error
        }
    }

    func disconnect() async {
        self.authPollingTask?.cancel()
        self.authPollingTask = nil
        self.sessionKey = nil
        self.credentialStore.remove(.lastFMSessionKey)
        self.credentialStore.remove(.lastFMUsername)
        self.authState = .disconnected
    }

    func updateNowPlaying(_ track: ScrobbleTrack) async throws {
        guard let sessionKey else { throw ScrobbleError.sessionExpired }
        var body = Self.payload(for: track)
        body["sk"] = .string(sessionKey)
        try await Self.checkForErrors(self.post("nowplaying", body: .object(body)))
    }

    func scrobble(_ tracks: [ScrobbleTrack]) async throws -> [ScrobbleResult] {
        guard let sessionKey else { throw ScrobbleError.sessionExpired }
        guard !tracks.isEmpty else { return [] }
        let scrobbles = tracks.map { track in
            var payload = Self.payload(for: track)
            payload["timestamp"] = .number(track.timestamp.timeIntervalSince1970.rounded(.down))
            return JSON.object(payload)
        }
        let response = try await self.post("scrobble", body: ["sk": .string(sessionKey), "scrobbles": .array(scrobbles)])
        try Self.checkForErrors(response)
        return Self.parseScrobbleResponse(response, tracks: tracks)
    }

    static func parseScrobbleResponse(_ response: JSON, tracks: [ScrobbleTrack]) -> [ScrobbleResult] {
        guard case .object = response["scrobbles"] else {
            return tracks.map { ScrobbleResult(track: $0, accepted: false, errorMessage: "Malformed response: missing scrobbles key") }
        }
        let scrobble = response["scrobbles", "scrobble"]
        let entries = if case .object = scrobble {
            [scrobble]
        } else {
            scrobble.array
        }
        return tracks.enumerated().map { index, track in
            let ignored = (entries.indices.contains(index) ? entries[index] : .null)["ignoredMessage"]
            let code = ignored["code"].string
            guard let code, code != "0" else { return ScrobbleResult(track: track, accepted: true) }
            let text = ignored["#text"].string ?? ""
            return ScrobbleResult(track: track, accepted: false, errorMessage: text.isEmpty ? "Ignored (code \(code))" : text)
        }
    }

    private func pollForSession(token: String) async {
        for _ in 0 ..< 60 {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            guard let json = try? await self.get("auth/session", token: token), json["error"].int != 14 else { continue }
            if let key = json["session", "key"].string, let name = json["session", "name"].string {
                do {
                    try self.credentialStore.set(key, for: .lastFMSessionKey)
                    try self.credentialStore.set(name, for: .lastFMUsername)
                } catch {
                    self.logger.error("Failed to store Last.fm session: \(error.localizedDescription)")
                    continue
                }
                self.sessionKey = key
                self.authState = .connected(username: name)
                return
            }
            if let message = json["message"].string {
                self.authState = .error(message)
                return
            }
        }
        self.authState = .error("Authorization timed out. Please try again.")
    }

    private func url(_ endpoint: String) throws -> URL {
        guard let workerBaseURL else { throw ScrobbleError.serviceUnavailable }
        return workerBaseURL.appending(path: endpoint)
    }

    private func get(_ endpoint: String, token: String? = nil) async throws -> JSON {
        let url = try self.url(endpoint).appending(queryItems: token.map { [URLQueryItem(name: "token", value: $0)] } ?? [])
        return try await JSON(data: self.session.data(from: url).0)
    }

    private func post(_ endpoint: String, body: JSON) async throws -> JSON {
        var request = try URLRequest(url: self.url(endpoint))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try body.data()
        let response = try await JSON(data: self.session.data(for: request).0)
        guard case .object = response else { throw ScrobbleError.invalidResponse("Invalid JSON response") }
        return response
    }

    private static func payload(for track: ScrobbleTrack) -> [String: JSON] {
        var payload: [String: JSON] = ["artist": .string(track.artist), "track": .string(track.title)]
        payload["album"] = track.album.map(JSON.string)
        payload["duration"] = track.duration.map { .number($0.rounded(.towardZero)) }
        return payload
    }

    private static func checkForErrors(_ response: JSON) throws {
        switch response["error"] {
        case let .number(code):
            switch Int(exactly: code) {
            case 4: throw ScrobbleError.sessionExpired
            case 9: throw ScrobbleError.invalidCredentials
            case 11, 16, 17: throw ScrobbleError.serviceUnavailable
            case 29: throw ScrobbleError.rateLimited
            default: throw ScrobbleError.invalidResponse("Last.fm error \(code.formatted(.number.grouping(.never))): \(response["message"].string ?? "Unknown error")")
            }
        case let .string(message):
            throw ScrobbleError.invalidResponse("Worker error: \(message)")
        default:
            return
        }
    }
}
