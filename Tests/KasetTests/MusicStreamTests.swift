import Foundation
import MusicStream
import Synchronization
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
        let request = try MusicStream.request(videoID: "song", visitor: "mock-visitor")
        #expect(!request.httpShouldHandleCookies)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "X-Goog-Visitor-Id") == "mock-visitor")
        let body = try JSON(data: #require(request.httpBody))
        #expect(body["context", "client", "visitorData"].string == "mock-visitor")
        #expect(body["contentCheckOk"].bool == true && body["racyCheckOk"].bool == true)
        #expect(try MusicStream.request(videoID: "song").value(forHTTPHeaderField: "X-Goog-Visitor-Id") == nil)
        let mime: JSON = "audio/mp4; codecs=\"mp4a.40.2\""
        let url: JSON = "https://example.googlevideo.com/test"
        let formats: JSON = [
            ["mimeType": mime, "url": url, "bitrate": 50],
            ["mimeType": mime, "url": url, "bitrate": 140, "averageBitrate": 130],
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
        #expect(WebPlaybackReason(error: YTMusicError.authExpired) == .denied)
        #expect(WebPlaybackReason(error: URLError(.timedOut)) == .network)
        #expect(WebPlaybackReason(error: YTMusicError.networkError(underlying: URLError(.notConnectedToInternet))) == .network)
    }
}

extension MusicStreamTests {
    static let mime: JSON = "audio/mp4; codecs=\"mp4a.40.2\""

    static func response(_ formats: JSON, manifest: JSON = .null, visitor: JSON = "mock-visitor") -> JSON {
        [
            "playabilityStatus": ["status": "OK"], "videoDetails": ["videoId": "song", "isLiveContent": false],
            "streamingData": ["adaptiveFormats": formats, "hlsManifestUrl": manifest], "responseContext": ["visitorData": visitor],
        ]
    }

    static let tracking: JSON = [
        "videostatsPlaybackUrl": ["baseUrl": "https://s.youtube.com/api/stats/playback?docid=song"],
        "videostatsWatchtimeUrl": ["baseUrl": "https://s.youtube.com/api/stats/watchtime?docid=song"],
        "videostatsScheduledFlushWalltimeSeconds": [10, 20, 30], "videostatsDefaultFlushIntervalSeconds": 40,
    ]

    static func xtags(_ content: String) -> JSON {
        let data = Data("\n\u{11}\n\u{5}acont\u{12}\(UnicodeScalar(UInt8(content.utf8.count)))\(content)".utf8)
        return .string(data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_"))
    }

    @Test("A dubbed video plays its original audio, then its default track, whatever the bitrates")
    func originalTrack() throws {
        let dub: JSON = [
            "mimeType": Self.mime, "url": "https://example.googlevideo.com/dub", "bitrate": 132,
            "audioTrack": ["id": "de.3", "audioIsDefault": false], "xtags": Self.xtags("dubbed"),
        ]
        let preferred: JSON = [
            "mimeType": Self.mime, "url": "https://example.googlevideo.com/default", "bitrate": 131,
            "audioTrack": ["id": "en.3", "audioIsDefault": true], "xtags": Self.xtags("dubbed-auto"),
        ]
        let original: JSON = [
            "mimeType": Self.mime, "url": "https://example.googlevideo.com/original", "bitrate": 130,
            "audioTrack": ["id": "ja.4", "audioIsDefault": false], "xtags": Self.xtags("original"),
        ]
        let all = try MusicStream.parse(Self.response([dub, preferred, original]).data(), videoID: "song", low: false)
        #expect(all.url.lastPathComponent == "original")
        let dubs = try MusicStream.parse(Self.response([dub, preferred]).data(), videoID: "song", low: false)
        #expect(dubs.url.lastPathComponent == "default")
    }

    @Test("A flagged visitor is replaced once before sign-in is reported")
    func visitorRetry() async throws {
        let visitors = Mutex<[String]>([])
        let session = MockURLProtocol.makeMockSession { request in
            let sent = request.value(forHTTPHeaderField: "X-Goog-Visitor-Id")
            let count = visitors.withLock { $0.append(sent ?? "none")
                return $0.count
            }
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            guard request.httpMethod == "POST" else {
                visitors.withLock { $0.removeLast() }
                return (response, Data("#EXT-X-MEDIA:URI=\"https://manifest.googlevideo.com/a\",TYPE=AUDIO,GROUP-ID=\"234\"".utf8))
            }
            let formats: JSON = [["mimeType": Self.mime, "url": "https://example.googlevideo.com/a", "bitrate": 130]]
            let blocked: JSON = ["playabilityStatus": ["status": "LOGIN_REQUIRED"], "responseContext": ["visitorData": .string("visitor-\(count)")]]
            let played = Self.response(formats, manifest: "https://manifest.googlevideo.com/variants", visitor: .string(sent ?? ""))
            return try (response, (sent == "visitor-1" || sent == "visitor-4" ? played : blocked).data())
        }
        defer { MockURLProtocol.reset(session: session) }
        let guest = MusicStream.Guest(session: session)
        #expect(try await guest.resolve(videoID: "song", low: false).bitrate == 130)
        #expect(visitors.withLock { $0 } == ["none", "visitor-1"])
        #expect(try await guest.resolve(videoID: "song", low: false).bitrate == 130)
        #expect(visitors.withLock { $0 } == ["none", "visitor-1", "visitor-1"])
        visitors.withLock { $0 = [] }
        let refused = MusicStream.Guest(session: MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return try (response, JSON.object(["playabilityStatus": ["status": "LOGIN_REQUIRED"]]).data())
        })
        await #expect(throws: MusicStream.Failure.signInRequired) { try await refused.resolve(videoID: "song", low: false) }
    }

    @Test("Guest audio plays as HLS segments of the selected track, never as a file")
    func delivery() async throws {
        let playlist = """
        #EXT-X-MEDIA:URI="https://manifest.googlevideo.com/low",TYPE=AUDIO,GROUP-ID="233",NAME="Default"
        #EXT-X-MEDIA:URI="https://manifest.googlevideo.com/dub",TYPE=AUDIO,GROUP-ID="234",YT-EXT-AUDIO-CONTENT-ID="de.3"
        #EXT-X-MEDIA:URI="https://manifest.googlevideo.com/own",TYPE=AUDIO,GROUP-ID="234",YT-EXT-AUDIO-CONTENT-ID="en.4"
        #EXT-X-MEDIA:URI="https://example.org/other",TYPE=AUDIO,GROUP-ID="235"
        """
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            guard request.httpMethod == "POST" else { return (response, Data(playlist.utf8)) }
            let listed = try JSON(data: InnerTubeServer.body(request))["videoId"].string == "song"
            let format: JSON = [
                "mimeType": Self.mime, "url": "https://example.googlevideo.com/file", "bitrate": 130,
                "audioTrack": ["id": "en.4", "audioIsDefault": true],
            ]
            var body = Self.response([format], manifest: listed ? "https://manifest.googlevideo.com/variants" : .null).object
            body["videoDetails"] = ["videoId": listed ? "song" : "file", "isLiveContent": false]
            return try (response, JSON.object(body).data())
        }
        defer { MockURLProtocol.reset(session: session) }
        let guest = MusicStream.Guest(session: session)
        #expect(try await guest.resolve(videoID: "song", low: false) == MusicStream.Audio(url: #require(URL(string: "https://manifest.googlevideo.com/own")), bitrate: 130))
        await #expect(throws: MusicStream.Failure.noAAC) { try await guest.resolve(videoID: "file", low: false) }
        await #expect(throws: MusicStream.Failure.noVideo) { try await guest.resolveVideo(videoID: "song") }
        #expect(MusicStream.rendition(playlist, low: false, track: nil)?.lastPathComponent == "dub")
        #expect(MusicStream.rendition(playlist, low: true, track: nil)?.lastPathComponent == "low")
        #expect(MusicStream.rendition(playlist, low: false, track: "ja.4") == nil)
        #expect(MusicStream.rendition("#EXT-X-MEDIA:URI=\"https://example.org/a\",TYPE=AUDIO,GROUP-ID=\"234\"", low: false, track: nil) == nil)
    }

    @Test("A denied playlist is a refusal, not a missing stream", arguments: [401, 403])
    func deniedPlaylist(status: Int) async {
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let isPlayer = request.httpMethod == "POST"
            let response = try #require(HTTPURLResponse(url: url, statusCode: isPlayer ? 200 : status, httpVersion: nil, headerFields: nil))
            let format: JSON = ["mimeType": Self.mime, "url": "https://example.googlevideo.com/file", "bitrate": 130]
            var body = Self.response([format], manifest: "https://manifest.googlevideo.com/variants").object
            body["videoDetails"] = ["videoId": "song", "isLiveContent": false]
            return try (response, isPlayer ? JSON.object(body).data() : Data())
        }
        defer { MockURLProtocol.reset(session: session) }
        let guest = MusicStream.Guest(session: session)
        await #expect(throws: MusicStream.Failure.refused) { try await guest.resolve(videoID: "song", low: false) }
        await #expect(throws: MusicStream.Failure.refused) { try await guest.resolveVideo(videoID: "song") }
    }

    @Test("Native video uses the whole manifest, limited to the original audio when a video is dubbed")
    func video() throws {
        let manifest = try #require(URL(string: "https://manifest.googlevideo.com/variants"))
        let playlist = """
        #EXTM3U
        #EXT-X-MEDIA:URI="https://manifest.googlevideo.com/dub",TYPE=AUDIO,GROUP-ID="234",YT-EXT-AUDIO-CONTENT-ID="en.3",DEFAULT=YES
        #EXT-X-MEDIA:URI="https://manifest.googlevideo.com/own",TYPE=AUDIO,GROUP-ID="234",YT-EXT-AUDIO-CONTENT-ID="ja.4",DEFAULT=NO
        #EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1920x1080,AUDIO="234"
        https://manifest.googlevideo.com/1080
        """
        #expect(MusicStream.video(playlist, manifest: manifest, track: nil) == manifest)
        #expect(MusicStream.video("#EXTM3U", manifest: manifest, track: nil) == nil)
        #expect(MusicStream.video(playlist, manifest: manifest, track: "de.3") == nil)
        let filtered = try #require(MusicStream.video(playlist, manifest: manifest, track: "ja.4"))
        let encoded = try #require(filtered.absoluteString.components(separatedBy: "base64,").last)
        let decoded = try #require(Data(base64Encoded: encoded))
        let text = try #require(String(bytes: decoded, encoding: .utf8))
        #expect(text.contains("/own") && text.contains("DEFAULT=YES") && text.contains("/1080"))
        #expect(!text.contains("/dub"))
    }

    static let playerScriptPaths = ["/iframe_api", "/s/player/0a1b2c3d/player_ias.vflset/en_US/base.js"]

    static func playerScriptSession() -> (URLSession, @Sendable () -> [String]) {
        let paths = Mutex<[String]>([])
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            paths.withLock { $0.append(url.path) }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            let frame = "var scriptUrl = 'https:\\/\\/www.youtube.com\\/s\\/player\\/0a1b2c3d\\/www-widgetapi.vflset\\/www-widgetapi.js';"
            return (response, Data((url.path == "/iframe_api" ? frame : "a={b:1,signatureTimestamp:20802,c:2}").utf8))
        }
        return (session, { paths.withLock { $0 } })
    }

    @Test("The signature timestamp is read once for each player version")
    func signatureTimestamp() async throws {
        let (session, paths) = Self.playerScriptSession()
        defer { MockURLProtocol.reset(session: session) }
        let script = MusicStream.PlayerScript(session: session)
        #expect(try await script.signatureTimestamp() == 20802)
        #expect(try await script.signatureTimestamp() == 20802)
        #expect(paths() == Self.playerScriptPaths)
    }

    @Test("Simultaneous lookups share one player script download")
    func simultaneousSignatureTimestamps() async throws {
        let (session, paths) = Self.playerScriptSession()
        defer { MockURLProtocol.reset(session: session) }
        let script = MusicStream.PlayerScript(session: session)
        let timestamps = try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0 ..< 8 {
                group.addTask { try await script.signatureTimestamp() }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(timestamps == Array(repeating: 20802, count: 8))
        #expect(paths() == Self.playerScriptPaths)
    }

    @Test("A player script download is cancelled only after every lookup waiting on it is cancelled")
    @MainActor
    func abandonedSignatureTimestamp() async throws {
        let session = StalledScriptRequest.session()
        defer { session.invalidateAndCancel() }
        let script = MusicStream.PlayerScript(session: session)
        let first = Task { try await script.signatureTimestamp() }
        let second = Task { try await script.signatureTimestamp() }
        try #require(await eventually { StalledScriptRequest.state.withLock { $0 == .loading(1) } })
        first.cancel()
        try await Task.sleep(for: .milliseconds(100))
        #expect(StalledScriptRequest.state.withLock { $0 == .loading(1) })
        second.cancel()
        try #require(await eventually { StalledScriptRequest.state.withLock { $0 == .cancelled } })
        await #expect(throws: (any Error).self) { try await first.value }
        await #expect(throws: (any Error).self) { try await second.value }
    }
}

@MainActor
extension MusicStreamTests {
    @Test("A native play is reported to the selected Music account as the web player reports it")
    func playReport() async throws {
        let server = InnerTubeServer { _ in (200, ["playbackTracking": Self.tracking]) }
        let client = try await server.client(authenticated: true)
        client.transport.accountVerified = { true }
        client.brandIdProvider = { "test-brand" }
        let report = try #require(await client.playReport(videoID: "song") { 20802 })
        #expect(report.schedule == [10, 20, 30] && report.interval == 40)
        await report.send(PlayReport.Flush(from: 1.5, to: 11.25, elapsed: 10, final: false))
        await report.send(PlayReport.Flush(from: 11.25, to: 12, elapsed: 11, final: true))
        #expect(server.requests.map(\.endpoint) == ["player", "/api/stats/playback", "/api/stats/watchtime", "/api/stats/watchtime"])
        let player = try #require(server.requests.first)
        #expect(player.body["videoId"].string == "song")
        #expect(player.body["playbackContext", "contentPlaybackContext", "signatureTimestamp"].int == 20802)
        #expect(player.body["context", "user", "onBehalfOfUser"].string == "test-brand")
        let queries = server.requests.dropFirst().map(\.query)
        #expect(queries.allSatisfy { $0["docid"] == "song" && $0["ver"] == "2" && $0["c"] == "WEB_REMIX" && $0["cpn"]?.count == 16 })
        #expect(Set(queries.compactMap { $0["cpn"] }).count == 1)
        #expect(queries[1]["st"] == "1.500" && queries[1]["et"] == "11.250" && queries[1]["rt"] == "10" && queries[1]["state"] == "playing")
        #expect(queries[1]["final"] == nil && queries[2]["final"] == "1" && queries[2]["state"] == "paused")
        #expect(server.requests.allSatisfy { $0.headers["Authorization"] != nil && $0.headers["Cookie"] != nil })
    }

    @Test("Plays are reported only for a signed-in account, to YouTube, and never for an unverified or changed account")
    func playReportBoundary() async throws {
        let foreign: JSON = ["videostatsPlaybackUrl": ["baseUrl": "https://example.org/api/stats/playback"]]
        let server = InnerTubeServer { request in (200, ["playbackTracking": request.body["videoId"].string == "foreign" ? foreign : Self.tracking]) }
        #expect(try await server.client().playReport(videoID: "song") { 20802 } == nil)
        let client = try await server.client(authenticated: true)
        client.transport.accountVerified = { true }
        await #expect(throws: YTMusicError.self) { try await client.playReport(videoID: "foreign") { 20802 } }
        #expect(server.requests.map(\.endpoint) == ["player"])
        await #expect(throws: CancellationError.self) {
            try await client.playReport(videoID: "song") {
                client.accountScopeProvider = { "different-account" }
                return 20802
            }
        }
        #expect(server.requests.map(\.endpoint) == ["player"])
        client.accountScopeProvider = nil
        let report = try #require(await client.playReport(videoID: "song") { 20802 })
        client.transport.accountVerified = { false }
        await report.send(PlayReport.Flush(from: 0, to: 10, elapsed: 10, final: false))
        #expect(try await client.playReport(videoID: "song") { 20802 } == nil)
        #expect(server.requests.map(\.endpoint) == ["player", "player", "/api/stats/playback"])
    }

    @Test("A denied player or stats request does not expire a working Music session", arguments: [401, 403])
    func playbackDenied(status: Int) async throws {
        let server = InnerTubeServer { _ in (status, [:]) }
        let client = try await server.client(authenticated: true)
        client.transport.accountVerified = { true }
        let account = try #require(client.transport.playbackAccount)
        do {
            _ = try await client.playReport(videoID: "song") { 20802 }
            Issue.record("Expected a rejected player request")
        } catch YTMusicError.authExpired {
            #expect(client.transport.playbackAccount == account)
        }
        #expect(server.requests.count == 1)
        let stats = InnerTubeServer { $0.endpoint == "player" ? (200, ["playbackTracking": Self.tracking]) : (status, [:]) }
        let listener = try await stats.client(authenticated: true)
        listener.transport.accountVerified = { true }
        do {
            _ = try await listener.playReport(videoID: "song") { 20802 }
            Issue.record("Expected a rejected stats request")
        } catch YTMusicError.authExpired {
            #expect(listener.transport.playbackAccount != nil)
        }
    }
}

private final class StalledScriptRequest: URLProtocol {
    enum State: Equatable { case idle, loading(Int), cancelled }
    static let state = Mutex(State.idle)

    static func session() -> URLSession {
        self.state.withLock { $0 = .idle }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Self.self]
        return URLSession(configuration: config)
    }

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.state.withLock { state in
            if case let .loading(count) = state {
                state = .loading(count + 1)
            } else {
                state = .loading(1)
            }
        }
    }

    override func stopLoading() {
        Self.state.withLock { $0 = .cancelled }
    }
}
