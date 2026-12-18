import Foundation
import MusicStream
import Testing
@testable import Kaset

@Suite(.tags(.service))
struct MusicStreamTests {
    @Test("A login challenge is distinct from an unsupported stream")
    func loginChallenge() throws {
        let response: JSON = ["playabilityStatus": ["status": "LOGIN_REQUIRED"]]
        let data = try response.data()
        #expect(throws: MusicStream.Failure.signInRequired) { try MusicStream.parse(data, videoID: "a", low: false) }
    }

    @Test("The guest client sends no credentials and chooses only direct AAC for the requested track")
    func streams() throws {
        let request = try MusicStream.request(videoID: "song")
        #expect(!request.httpShouldHandleCookies)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let mime: JSON = "audio/mp4; codecs=\"mp4a.40.2\""
        let url: JSON = "https://example.googlevideo.com/test"
        let formats: JSON = [
            ["mimeType": mime, "url": url, "bitrate": 50],
            ["mimeType": mime, "url": url, "bitrate": 130],
            ["mimeType": mime, "url": "https://example.org/test", "bitrate": 256],
            ["mimeType": mime, "url": url, "drmFamilies": ["mock"], "bitrate": 320],
            ["mimeType": "audio/webm", "url": url, "bitrate": 180],
            ["mimeType": mime, "bitrate": 200],
        ]
        var response: [String: JSON] = [
            "playabilityStatus": ["status": "OK"], "videoDetails": ["videoId": "song", "isLiveContent": false],
            "streamingData": ["adaptiveFormats": formats],
        ]
        let data = try JSON.object(response).data()
        #expect(try MusicStream.parse(data, videoID: "song", low: false).bitrate == 130)
        #expect(try MusicStream.parse(data, videoID: "song", low: true).bitrate == 50)
        #expect(throws: MusicStream.Failure.self) { try MusicStream.parse(data, videoID: "other", low: false) }
        response["adPlacements"] = [[:]]
        #expect(throws: MusicStream.Failure.ads) { try MusicStream.parse(JSON.object(response).data(), videoID: "song", low: false) }
    }

    @Test("Unsupported audio, live streams and transport errors have distinct fallback reasons")
    func fallbackReasons() throws {
        let empty: JSON = ["adaptiveFormats": []]
        for live in [true, false] {
            let response: JSON = [
                "playabilityStatus": ["status": "OK"], "videoDetails": ["videoId": "a", "isLiveContent": .bool(live)], "streamingData": empty,
            ]
            do {
                _ = try MusicStream.parse(response.data(), videoID: "a", low: false)
                Issue.record("Expected WebKit fallback")
            } catch {
                #expect(WebPlaybackReason(error: error) == (live ? .live : .noAAC))
            }
        }
        #expect(WebPlaybackReason(error: MusicStream.Failure.unavailable) == .unavailable)
        #expect(WebPlaybackReason(error: MusicStream.Failure.ads) == .ad)
        #expect(WebPlaybackReason(error: MusicStream.Failure.playerScript) == .playerScript)
        #expect(WebPlaybackReason(error: YTMusicError.authExpired) == .denied)
        #expect(WebPlaybackReason(error: URLError(.timedOut)) == .network)
        #expect(WebPlaybackReason(error: YTMusicError.networkError(underlying: URLError(.notConnectedToInternet))) == .network)
    }
}

@MainActor
extension MusicStreamTests {
    private static func loginRequired(_: String, _: Bool) async throws -> NativeAudioStream {
        throw MusicStream.Failure.signInRequired
    }

    private static func streamServer() -> InnerTubeServer {
        InnerTubeServer { _ in
            let mime: JSON = "audio/mp4; codecs=\"mp4a.40.2\""
            return (200, [
                "playabilityStatus": ["status": "OK"],
                "videoDetails": ["videoId": "song", "isLiveContent": false],
                "streamingData": ["adaptiveFormats": [
                    ["mimeType": mime, "url": "https://example.googlevideo.com/low", "bitrate": 50],
                    ["mimeType": mime, "url": "https://example.googlevideo.com/high", "bitrate": 130],
                ]],
            ])
        }
    }

    @Test("Only a login challenge retries with the selected Music account and requested audio quality")
    func authenticatedAudio() async throws {
        let server = Self.streamServer()
        let client = try await server.client(authenticated: true)
        client.brandIdProvider = { "test-brand" }
        let low = try await client.audioStream(videoID: "song", low: true, guest: Self.loginRequired)
        let high = try await client.audioStream(videoID: "song", low: false, guest: Self.loginRequired)
        #expect(low.info == .init(bitrate: 50, source: .account))
        #expect(high.info == .init(bitrate: 130, source: .account))
        #expect(low.url.lastPathComponent == "low")
        #expect(high.url.lastPathComponent == "high")
        #expect(server.requests.map(\.endpoint) == ["player", "player"])
        let request = try #require(server.requests.first)
        #expect(request.body["videoId"].string == "song")
        #expect(request.body["context", "client", "clientName"].string == "WEB_REMIX")
        #expect(request.body["context", "user", "onBehalfOfUser"].string == "test-brand")
        let authenticated = request.headers["Authorization"] != nil && request.headers["Cookie"] != nil
        #expect(authenticated)
        await #expect(throws: MusicStream.Failure.unavailable) {
            try await client.audioStream(videoID: "other", low: false, guest: Self.loginRequired)
        }
    }

    @Test("Refreshing an account stream preserves quality and never switches accounts")
    func refreshAccount() async throws {
        let server = Self.streamServer()
        let client = try await server.client(authenticated: true)
        let original = try await client.audioStream(videoID: "song", low: true, guest: Self.loginRequired)
        let refresh = try #require(original.refresh)
        let new = try await refresh()
        #expect(new.info == .init(bitrate: 50, source: .account))
        client.accountScopeProvider = { "new-scope" }
        await #expect(throws: CancellationError.self) { try await refresh() }
        #expect(server.requests.map { $0.body["videoId"].string } == ["song", "song"])
    }

    @Test("Guest success and unsupported streams never use the account")
    func noUnnecessaryRetry() async throws {
        let server = InnerTubeServer { _ in (200, [:]) }
        let client = try await server.client(authenticated: true)
        let guest = URL(fileURLWithPath: "/guest")
        let stream = try await client.audioStream(videoID: "song", low: false) { _, _ in TestFixtures.audioStream(guest) }
        #expect(stream.url == guest)
        #expect(stream.info == .init(bitrate: 128_000, source: .guest))
        await #expect(throws: MusicStream.Failure.unavailable) {
            try await client.audioStream(videoID: "song", low: false) { _, _ in throw MusicStream.Failure.unavailable }
        }
        #expect(server.requests.isEmpty)
    }

    @Test("An absent or changed account prevents a signed-in player request")
    func accountBoundary() async throws {
        let server = InnerTubeServer { _ in (200, [:]) }
        let signedOut = try await server.client()
        await #expect(throws: MusicStream.Failure.signInRequired) {
            try await signedOut.audioStream(videoID: "song", low: false, guest: Self.loginRequired)
        }
        let client = try await server.client(authenticated: true)
        await #expect(throws: CancellationError.self) {
            try await client.audioStream(videoID: "song", low: false) { _, _ in
                client.accountScopeProvider = { "different-account" }
                throw MusicStream.Failure.signInRequired
            }
        }
        #expect(server.requests.isEmpty)
    }

    @Test("A denied player request does not expire a working Music session", arguments: [401, 403])
    func playbackDenied(status: Int) async throws {
        let server = InnerTubeServer { _ in (status, [:]) }
        let client = try await server.client(authenticated: true)
        let account = try #require(client.transport.playbackAccount)
        do {
            _ = try await client.audioStream(videoID: "song", low: false, guest: Self.loginRequired)
            Issue.record("Expected a rejected player request")
        } catch YTMusicError.authExpired {
            #expect(client.transport.playbackAccount == account)
        }
        #expect(server.requests.count == 1)
    }
}
