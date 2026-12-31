import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct LastFMServiceTests {
    private let store = KeychainCredentialStore(servicePrefix: "test.lastfm.\(UUID().uuidString)")

    private func makeService(session: URLSession = .shared) -> LastFMService {
        LastFMService(credentialStore: self.store, workerBaseURL: URL(string: "https://test.workers.dev"), session: session)
    }

    private func nowPlayingErrors(codes: [String]) async throws -> [ScrobbleError?] {
        let session = MockURLProtocol.makeMockSession()
        defer { MockURLProtocol.reset(session: session) }
        try self.store.set("mock-token", for: .lastFMSessionKey)
        try self.store.set("testuser", for: .lastFMUsername)
        defer {
            self.store.remove(.lastFMSessionKey)
            self.store.remove(.lastFMUsername)
        }
        let service = self.makeService(session: session)
        service.restoreSession()
        var errors: [ScrobbleError?] = []
        for code in codes {
            MockURLProtocol.setRequestHandler(for: session) { request in
                let url = try #require(request.url)
                let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                return (response, Data("{\"error\": \(code), \"message\": \"Rejected\"}".utf8))
            }
            await errors.append(#expect(throws: ScrobbleError.self) {
                try await service.updateNowPlaying(ScrobbleTrack(title: "Song", artist: "Artist"))
            })
        }
        return errors
    }

    @Test("Maps known Last.fm error codes")
    func knownErrorCodes() async throws {
        let errors = try await self.nowPlayingErrors(codes: ["4", "9", "11", "16", "17", "29"])
        #expect(errors == [
            .sessionExpired, .invalidCredentials, .serviceUnavailable, .serviceUnavailable, .serviceUnavailable, .rateLimited,
        ])
    }

    @Test("Reports error codes that do not fit an integer")
    func unrepresentableErrorCodes() async throws {
        for error in try await self.nowPlayingErrors(codes: ["1e300", "-1e300", "4.5"]) {
            guard case let .invalidResponse(message) = error else {
                Issue.record("Expected an invalid response error, got \(String(describing: error))")
                continue
            }
            #expect(message.hasSuffix("Rejected"))
        }
    }

    @Test("Restores a stored session and disconnect clears it")
    func restoreAndDisconnect() async throws {
        let service = self.makeService()
        service.restoreSession()
        #expect(service.authState == .disconnected)

        try self.store.set("mock-token", for: .lastFMSessionKey)
        try self.store.set("testuser", for: .lastFMUsername)
        service.restoreSession()
        #expect(service.authState == .connected(username: "testuser"))

        await service.disconnect()
        #expect(service.authState == .disconnected)
        #expect(self.store.value(for: .lastFMSessionKey) == nil)
        #expect(self.store.value(for: .lastFMUsername) == nil)
    }

    @Test("Requires a session before talking to Last.fm")
    func requiresSession() async {
        let service = self.makeService()
        let track = ScrobbleTrack(title: "Song", artist: "Artist")
        await #expect(throws: ScrobbleError.sessionExpired) { try await service.scrobble([track]) }
        await #expect(throws: ScrobbleError.sessionExpired) { try await service.updateNowPlaying(track) }
    }

    @Test(
        "Reads accepted and ignored scrobbles from the response",
        arguments: [
            (["scrobble": ["ignoredMessage": ["#text": ""]]], [nil]),
            (["scrobble": ["ignoredMessage": ["#text": "", "code": "0"]]], [nil]),
            (["scrobble": ["ignoredMessage": ["#text": "Track was ignored", "code": "1"]]], ["Track was ignored"]),
            (["scrobble": ["ignoredMessage": ["#text": "", "code": "2"]]], ["Ignored (code 2)"]),
            (
                ["scrobble": [["ignoredMessage": ["#text": ""]], ["ignoredMessage": ["#text": "Bad", "code": "1"]]]],
                [nil, "Bad"]
            ),
        ] as [(JSON, [String?])]
    )
    func parseScrobbleResponse(scrobbles: JSON, errors: [String?]) {
        let tracks = errors.map { _ in ScrobbleTrack(title: "Song", artist: "Artist") }
        let results = LastFMService.parseScrobbleResponse(["scrobbles": scrobbles], tracks: tracks)
        #expect(results.map(\.accepted) == errors.map { $0 == nil })
        #expect(results.map(\.errorMessage) == errors)
    }

    @Test("Rejects every track when the response has no scrobbles")
    func malformedResponse() {
        let tracks = [ScrobbleTrack(title: "A", artist: "Artist"), ScrobbleTrack(title: "B", artist: "Artist")]
        let results = LastFMService.parseScrobbleResponse(["status": "ok"], tracks: tracks)
        #expect(results.allSatisfy { !$0.accepted && $0.errorMessage == "Malformed response: missing scrobbles key" })
    }

    @Test("Auth state and errors describe themselves")
    func descriptions() {
        #expect(ScrobbleAuthState.connected(username: "user").isConnected)
        #expect(!ScrobbleAuthState.error("x").isConnected)
        let errors: [ScrobbleError] = [.invalidCredentials, .sessionExpired, .rateLimited, .serviceUnavailable, .invalidResponse("x")]
        #expect(errors.allSatisfy { $0.errorDescription?.isEmpty == false })
    }
}
