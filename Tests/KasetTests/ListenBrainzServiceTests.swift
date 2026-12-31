import Foundation
import Synchronization
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct ListenBrainzServiceTests {
    private final class Requests: Sendable {
        let all = Mutex<[(request: URLRequest, body: Data)]>([])

        static func read(_ stream: InputStream) -> Data {
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
                data.append(contentsOf: buffer[..<count])
            }
            return data
        }
    }

    private let store = KeychainCredentialStore(servicePrefix: "test.listenbrainz.\(UUID().uuidString)")
    private let requests = Requests()

    private func withService(
        connected: Bool = true,
        respond: @escaping @Sendable (URLRequest, JSON) -> (Int, String),
        run: (ListenBrainzService) async throws -> Void
    ) async throws {
        let session = MockURLProtocol.makeMockSession { [requests] request in
            let body = request.httpBodyStream.map(Requests.read) ?? Data()
            requests.all.withLock { $0.append((request, body)) }
            let (status, text) = respond(request, (try? JSON(data: body)) ?? .null)
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            return (response, Data(text.utf8))
        }
        defer {
            MockURLProtocol.reset(session: session)
            self.store.remove(.listenBrainzToken)
            self.store.remove(.listenBrainzUsername)
        }
        if connected {
            try self.store.set("mock-token", for: .listenBrainzToken)
            try self.store.set("testuser", for: .listenBrainzUsername)
        }
        let service = ListenBrainzService(credentialStore: self.store, session: session, requestInterval: .zero)
        service.restoreSession()
        try await run(service)
    }

    @Test("Connects with a valid token, stores it, and disconnect clears it")
    func connect() async throws {
        try await self.withService(connected: false) { _, _ in
            (200, #"{"code":200,"message":"Token valid.","valid":true,"user_name":"testuser"}"#)
        } run: { service in
            #expect(service.authState == .disconnected)
            try await service.connect(token: " mock-token\n")
            #expect(service.authState == .connected(username: "testuser"))
            #expect(self.store.value(for: .listenBrainzToken) == "mock-token")
            let request = try #require(self.requests.all.withLock { $0.first?.request })
            #expect(request.url?.absoluteString == "https://api.listenbrainz.org/1/validate-token")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Token mock-token")

            await service.disconnect()
            #expect(service.authState == .disconnected)
            #expect(self.store.value(for: .listenBrainzToken) == nil)
            #expect(self.store.value(for: .listenBrainzUsername) == nil)
        }
    }

    @Test("Rejects an invalid token without storing it")
    func invalidToken() async throws {
        try await self.withService(connected: false) { _, _ in
            (200, #"{"code":200,"message":"Token invalid.","valid":false}"#)
        } run: { service in
            await #expect(throws: ScrobbleError.invalidCredentials) { try await service.connect(token: "mock-token") }
            guard case .error = service.authState else {
                Issue.record("Expected an error state, got \(service.authState)")
                return
            }
            #expect(self.store.value(for: .listenBrainzToken) == nil)
        }
    }

    @Test("Cancelling while a token is checked leaves the service disconnected")
    func cancelConnection() async throws {
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, Data(#"{"valid":true,"user_name":"testuser"}"#.utf8))
        }
        defer { MockURLProtocol.reset(session: session) }
        MockURLProtocol.holdResponses(for: session, untilRequests: 2)
        let service = ListenBrainzService(credentialStore: self.store, session: session)
        let connection = Task { try await service.connect(token: "mock-token") }
        while service.authState != .authenticating {
            await Task.yield()
        }
        await service.disconnect()
        MockURLProtocol.holdResponses(for: session, untilRequests: 0)
        try await connection.value
        #expect(service.authState == .disconnected)
        #expect(self.store.value(for: .listenBrainzToken) == nil)
    }

    @Test("Submits a listen with its metadata")
    func submitsListen() async throws {
        try await self.withService { _, _ in (200, #"{"status":"ok"}"#) } run: { service in
            let track = ScrobbleTrack(
                title: "Song", artist: "Artist", album: "Album", duration: 200.4,
                timestamp: Date(timeIntervalSince1970: 1_700_000_000.9), videoId: "v"
            )
            #expect(try await service.scrobble([track]).map(\.accepted) == [true])
            let sent = try #require(self.requests.all.withLock { $0.first })
            #expect(sent.request.url?.absoluteString == "https://api.listenbrainz.org/1/submit-listens")
            #expect(sent.request.httpMethod == "POST")
            let text = String(bytes: sent.body, encoding: .utf8) ?? ""
            #expect(text.contains(#""listened_at":1700000000,"#))
            #expect(text.contains(#""duration_ms":200400,"#))
            let body = try JSON(data: sent.body)
            #expect(body["listen_type"].string == "single")
            let metadata = body["payload"][0]["track_metadata"]
            #expect(metadata["artist_name"].string == "Artist")
            #expect(metadata["track_name"].string == "Song")
            #expect(metadata["release_name"].string == "Album")
            #expect(!text.contains("origin_url"))
            #expect(sent.request.value(forHTTPHeaderField: "User-Agent")?.contains("https://github.com/sozercan/kaset") == true)
        }
    }

    @Test("Now playing omits the timestamp and unknown metadata")
    func nowPlaying() async throws {
        try await self.withService { _, _ in (200, #"{"status":"ok"}"#) } run: { service in
            try await service.updateNowPlaying(ScrobbleTrack(title: "Song", artist: "Artist", duration: .infinity))
            let body = try JSON(data: #require(self.requests.all.withLock { $0.first?.body }))
            #expect(body["listen_type"].string == "playing_now")
            #expect(!body["payload"][0]["listened_at"].exists)
            #expect(!body["payload"][0]["track_metadata", "release_name"].exists)
            #expect(!body["payload"][0]["track_metadata", "additional_info", "duration_ms"].exists)
        }
    }

    @Test("Isolates a listen that makes ListenBrainz refuse the whole batch")
    func isolatesInvalidListen() async throws {
        try await self.withService { _, body in
            body["payload"].array.contains { $0["track_metadata", "artist_name"].string?.isEmpty == true }
                ? (400, #"{"code":400,"error":"artist_name is empty"}"#)
                : (200, #"{"status":"ok"}"#)
        } run: { service in
            let tracks = ["A", "B", "", "D"].map { ScrobbleTrack(title: "Song", artist: $0) }
            let results = try await service.scrobble(tracks)
            #expect(results.map(\.track) == tracks)
            #expect(results.map(\.accepted) == [true, true, false, true])
            #expect(results.map(\.isPermanent) == [false, false, true, false])
            #expect(results[2].errorMessage == "artist_name is empty")
        }
    }

    @Test("Maps HTTP failures", arguments: [
        (401, ScrobbleError.sessionExpired), (429, .rateLimited), (503, .serviceUnavailable),
    ])
    func httpErrors(status: Int, error: ScrobbleError) async throws {
        try await self.withService { _, _ in (status, "{}") } run: { service in
            await #expect(throws: error) { try await service.scrobble([ScrobbleTrack(title: "Song", artist: "Artist")]) }
        }
    }

    @Test("Asks for a new token when ListenBrainz refuses the stored one")
    func expiredToken() async throws {
        try await self.withService { _, _ in (401, #"{"code":401,"error":"Invalid authorization token."}"#) } run: { service in
            let track = ScrobbleTrack(title: "Song", artist: "Artist")
            await #expect(throws: ScrobbleError.sessionExpired) { try await service.scrobble([track]) }
            #expect(service.authState == .error("Invalid authorization token."))
        }
    }

    @Test("Keeps accepted listens when a split batch fails partway")
    func partialSplit() async throws {
        try await self.withService { _, body in
            switch body["payload"].array.count {
            case 2: (400, "{}")
            default: body["payload"][0]["track_metadata", "artist_name"].string == "A" ? (200, "{}") : (503, "{}")
            }
        } run: { service in
            let results = try await service.scrobble(["A", "B"].map { ScrobbleTrack(title: "Song", artist: $0) })
            #expect(results.map(\.accepted) == [true, false])
            #expect(results.map(\.isPermanent) == [false, false])
        }
    }

    @Test("Spaces out requests")
    func pacing() async throws {
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, Data(#"{"valid":true,"user_name":"testuser"}"#.utf8))
        }
        defer {
            MockURLProtocol.reset(session: session)
            self.store.remove(.listenBrainzToken)
            self.store.remove(.listenBrainzUsername)
        }
        let service = ListenBrainzService(credentialStore: self.store, session: session, requestInterval: .milliseconds(200))
        let start = ContinuousClock.now
        try await service.connect(token: "mock-token")
        try await service.updateNowPlaying(ScrobbleTrack(title: "Song", artist: "Artist"))
        #expect(ContinuousClock.now - start >= .milliseconds(200))
    }

    @Test("Requires a token before talking to ListenBrainz")
    func requiresToken() async {
        let service = ListenBrainzService(credentialStore: self.store)
        let track = ScrobbleTrack(title: "Song", artist: "Artist")
        await #expect(throws: ScrobbleError.sessionExpired) { try await service.scrobble([track]) }
        await #expect(throws: ScrobbleError.sessionExpired) { try await service.updateNowPlaying(track) }
    }
}
