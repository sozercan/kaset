import Foundation
import MusicStream
import Synchronization
import Testing
@testable import Kaset

@Suite(.serialized)
struct AccountAudioTests {
    private static let address = "https://rr1.googlevideo.com/videoplayback?expire=1&sparams=expire%2Cn&n=abc&lsig=l%3D%3D"

    private static func format(_ itag: Int, _ fields: [String: JSON] = [:]) -> JSON {
        let base: [String: JSON] = ["itag": .number(Double(itag)), "mimeType": MusicStreamTests.mime, "bitrate": 256, "indexRange": ["start": "700", "end": "900"]]
        return .object(base.merging(fields) { $1 })
    }

    private static func reversed(_: String, _ value: String) -> String {
        String(value.reversed())
    }

    @Test("Premium audio does not substitute a dub when only the standard stream has the original")
    func originalTrack() throws {
        let original: JSON = "https://rr1.googlevideo.com/original"
        let dub = Self.format(141, ["url": "https://rr1.googlevideo.com/dub", "audioTrack": ["audioIsDefault": true]])
        let fields: [String: JSON] = ["url": original, "xtags": MusicStreamTests.xtags("original"), "audioTrack": ["audioIsDefault": false]]
        let standard = try MusicStreamTests.response([dub, Self.format(140, fields)]).data()
        #expect(throws: MusicStream.Failure.noAAC) { try MusicStream.file(standard, videoID: "song", solve: Self.reversed) }
        let premium = try MusicStreamTests.response([dub, Self.format(141, fields)]).data()
        #expect(try MusicStream.file(premium, videoID: "song", solve: Self.reversed).url.lastPathComponent == "original")
    }

    @Test("A Premium response yields the 256 kbps file with its challenges solved and other parameters untouched")
    func solvedFile() throws {
        let cipher = "s=xy%3D%2B&sp=sig&url=" + (Self.address.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        let formats: JSON = [Self.format(140, ["url": .string(Self.address)]), Self.format(141, ["signatureCipher": .string(cipher)])]
        let file = try MusicStream.file(MusicStreamTests.response(formats).data(), videoID: "song", solve: Self.reversed)
        #expect(file.url.absoluteString == "https://rr1.googlevideo.com/videoplayback?expire=1&sparams=expire%2Cn&n=cba&lsig=l%3D%3D&sig=%2B%3Dyx")
        #expect(file.index == 900)
        #expect(file.bitrate == 256)
        let plain = try MusicStream.file(MusicStreamTests.response([Self.format(141, ["url": .string(Self.address)])]).data(), videoID: "song", solve: Self.reversed)
        #expect(plain.url.absoluteString.hasSuffix("n=cba&lsig=l%3D%3D"))
    }

    @Test("Responses without a usable 256 kbps file are refused before any challenge is solved")
    func refusedFile() throws {
        let unsolved: MusicStream.Solve = { _, _ in
            Issue.record("No challenge should be solved")
            return ""
        }
        let standard = try MusicStreamTests.response([Self.format(140, ["url": .string(Self.address)])]).data()
        #expect(throws: MusicStream.Failure.noAAC) { try MusicStream.file(standard, videoID: "song", solve: unsolved) }
        var ads = MusicStreamTests.response([Self.format(141, ["url": .string(Self.address)])]).object
        ads["adPlacements"] = [["adPlacementRenderer": [:]]]
        #expect(throws: MusicStream.Failure.ads) { try MusicStream.file(JSON.object(ads).data(), videoID: "song", solve: unsolved) }
        let foreign = try MusicStreamTests.response([Self.format(141, ["url": "https://example.org/videoplayback?n=abc"])]).data()
        #expect(throws: MusicStream.Failure.noAAC) { try MusicStream.file(foreign, videoID: "song", solve: unsolved) }
        let unindexed = try MusicStreamTests.response([Self.format(141, ["url": .string(Self.address), "indexRange": .null])]).data()
        #expect(throws: MusicStream.Failure.noAAC) { try MusicStream.file(unindexed, videoID: "song", solve: unsolved) }
        let unsigned = try MusicStreamTests.response([Self.format(141, ["signatureCipher": "url=https%3A%2F%2Frr1.googlevideo.com%2Fa"])]).data()
        #expect(throws: MusicStream.Failure.noAAC) { try MusicStream.file(unsigned, videoID: "song", solve: unsolved) }
        #expect(throws: MusicStream.Failure.unavailable) {
            try MusicStream.file(MusicStreamTests.response([Self.format(141, ["url": .string(Self.address)])]).data(), videoID: "song") { _, _ in "" }
        }
    }

    private static func header(firstOffset: UInt64? = nil) -> Data {
        func bytes(_ value: UInt64, _ count: Int) -> [UInt8] {
            (0 ..< count).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
        let width = firstOffset == nil ? 4 : 8
        var header = bytes(16, 4) + Array("ftyp".utf8) + bytes(0, 8)
        header += bytes(firstOffset == nil ? 56 : 64, 4) + Array("sidx".utf8) + bytes(firstOffset == nil ? 0 : 1, 1) + bytes(0, 3)
        header += bytes(1, 4) + bytes(1000, 4) + bytes(0, width) + bytes(firstOffset ?? 4, width) + bytes(0, 2) + bytes(2, 2)
        header += bytes(300, 4) + bytes(10000, 4) + bytes(0, 4) + bytes(200, 4) + bytes(2500, 4) + bytes(0, 4)
        return Data(header)
    }

    private static func expectedPlaylist(_ url: URL) -> String {
        """
        #EXTM3U
        #EXT-X-VERSION:8
        #EXT-X-DEFINE:NAME="file",VALUE="\(url.absoluteString)"
        #EXT-X-TARGETDURATION:10
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXT-X-MAP:URI="{$file}",BYTERANGE="16@0"
        #EXTINF:10.00000,
        #EXT-X-BYTERANGE:300@76
        {$file}
        #EXTINF:2.50000,
        #EXT-X-BYTERANGE:200@376
        {$file}
        #EXT-X-ENDLIST

        """
    }

    @Test("The file index becomes a byte-range playlist with the real segment lengths")
    func playlist() throws {
        let header = Self.header()
        let url = try #require(URL(string: "https://rr1.googlevideo.com/videoplayback?n=a"))
        #expect(MusicStream.playlist(header, url: url) == Self.expectedPlaylist(url))
        #expect(MusicStream.playlist(header.prefix(60), url: url) == nil)
        #expect(MusicStream.playlist(header.prefix(16), url: url) == nil)
        #expect(MusicStream.playlist(Data(repeating: 0, count: 4) + Data("sidx".utf8) + Data(repeating: 0, count: 60), url: url) == nil)
    }

    @Test("Version 1 indexes must fit the initial offset and every segment in an Int")
    func wideOffsets() throws {
        let url = try #require(URL(string: "https://rr1.googlevideo.com/videoplayback"))
        let header = Self.header(firstOffset: 4)
        #expect(MusicStream.playlist(header, url: url)?.contains("300@84") == true)
        let limit = UInt64(Int.max)
        let lastStart = limit - UInt64(header.count)
        for offset in [limit + 1, limit, lastStart, lastStart - 300] {
            #expect(MusicStream.playlist(Self.header(firstOffset: offset), url: url) == nil)
        }
    }

    private static func scriptResponse(_ request: URLRequest, script: String = "a={signatureTimestamp:20802}") throws -> (HTTPURLResponse, Data) {
        let url = try #require(request.url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        let frame = "var scriptUrl = 'https:\\/\\/www.youtube.com\\/s\\/player\\/0a1b2c3d\\/www-widgetapi.vflset\\/www-widgetapi.js';"
        return (response, Data((url.path == "/iframe_api" ? frame : script).utf8))
    }

    @Test("Cancelled account preparation sends no index request")
    func cancelledIndex() async throws {
        let requested = Mutex(false)
        let session = MockURLProtocol.makeMockSession { request in
            if request.url?.path == "/audio" {
                requested.withLock { $0 = true }
            }
            return try Self.scriptResponse(request)
        }
        defer { MockURLProtocol.reset(session: session) }
        let player = try await MusicStream.PlayerScript(session: session).player()
        let data = try MusicStreamTests.response([Self.format(141, ["url": "https://rr1.googlevideo.com/audio"])]).data()
        let gate = AsyncGate()
        let task = Task {
            await gate.wait()
            return try await MusicStream.Solver(session: session).audio(data, videoID: "song", player: player)
        }
        task.cancel()
        await gate.open()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!requested.withLock { $0 })
    }

    @Test("An index request rejects a full response or a partial response beyond the requested range", arguments: [200, 206])
    func oversizedIndex(status: Int) async throws {
        let header = Self.header()
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            guard url.path == "/audio" else { return try Self.scriptResponse(request) }
            #expect(request.value(forHTTPHeaderField: "Range") == "bytes=0-\(header.count - 1)")
            let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            return (response, status == 200 ? header : header + Data([0]))
        }
        defer { MockURLProtocol.reset(session: session) }
        let player = try await MusicStream.PlayerScript(session: session).player()
        let format = Self.format(141, ["url": "https://rr1.googlevideo.com/audio", "indexRange": ["end": .string(String(header.count - 1))]])
        let data = try MusicStreamTests.response([format]).data()
        let solver = MusicStream.Solver(session: session)
        await #expect(throws: MusicStream.Failure.unavailable) { try await solver.audio(data, videoID: "song", player: player) }
    }

    @Test("JavaScriptCore processes both parameters before requesting the index and building the playlist")
    func accountPlaylist() async throws {
        let script = """
        (function () {
            const config = {signatureTimestamp:20802};
            class Parameters extends Map {
                update() { this.set("n", "test-n-" + this.get("n")); }
            }
            function makeURL(address, key, value) {
                const params = new Parameters();
                params.set("alr", "yes");
                params.set(key, "test-s-" + value);
                return params;
            }
        }).call(this);
        """
        let header = Self.header()
        let expected = try #require(URL(string: "https://rr1.googlevideo.com/audio?n=test-n-abc&sig=test-s-xyz"))
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            guard url.path == "/audio" else { return try Self.scriptResponse(request, script: script) }
            #expect(url == expected)
            #expect(request.value(forHTTPHeaderField: "Range") == "bytes=0-\(header.count - 1)")
            let response = try #require(HTTPURLResponse(url: url, statusCode: 206, httpVersion: nil, headerFields: nil))
            return (response, header)
        }
        defer { MockURLProtocol.reset(session: session) }
        let player = try await MusicStream.PlayerScript(session: session).player()
        let cipher: JSON = "s=xyz&sp=sig&url=https%3A%2F%2Frr1.googlevideo.com%2Faudio%3Fn%3Dabc"
        let format = Self.format(141, ["signatureCipher": cipher, "indexRange": ["end": .string(String(header.count - 1))]])
        let data = try MusicStreamTests.response([format]).data()
        let audio = try await MusicStream.Solver(session: session).audio(data, videoID: "song", player: player)
        let playlist = Data(Self.expectedPlaylist(expected).utf8).base64EncodedString()
        #expect(audio.requiresAccount)
        #expect(audio.url.absoluteString == "data:application/vnd.apple.mpegurl;base64,\(playlist)")
    }

    @Test("The bundled solver loads, and an unreadable player script falls back without requesting the file")
    func unreadableScript() async throws {
        #expect(MusicStream.Solver.source("yt.solver.lib.min")?.isEmpty == false)
        #expect(MusicStream.Solver.source("yt.solver.core.min")?.isEmpty == false)
        let requests = Mutex(0)
        let session = MockURLProtocol.makeMockSession { request in
            requests.withLock { $0 += 1 }
            return try Self.scriptResponse(request)
        }
        defer { MockURLProtocol.reset(session: session) }
        let player = try await MusicStream.PlayerScript(session: session).player()
        let response = try MusicStreamTests.response([Self.format(141, ["url": .string(Self.address)])]).data()
        let solver = MusicStream.Solver(session: session)
        for _ in 0 ..< 2 {
            await #expect(throws: MusicStream.Failure.unavailable) { try await solver.audio(response, videoID: "song", player: player) }
        }
        #expect(requests.withLock { $0 } == 2)
    }
}

@MainActor
extension AccountAudioTests {
    enum Stall: CaseIterable {
        case script, player, stop, expiry
    }

    @Test("A stalled account request leaves time for native guest playback unless stopped", arguments: Stall.allCases)
    func stalledAccount(stall: Stall) async throws {
        let harness = PlayerHarness()
        let url = try TestFixtures.makeSilentAudio()
        defer { harness.tearDown(removing: url) }
        let session = StalledAudioRequest.session()
        defer { session.invalidateAndCancel() }
        let client = try await InnerTubeServer.client(session: session, authenticated: true, identity: .verified)
        let (auth, accounts) = try await harness.verifiedPlayback()
        let scripts = MockURLProtocol.makeMockSession { try Self.scriptResponse($0) }
        defer { MockURLProtocol.reset(session: scripts) }
        let stallsPlayer = stall == .player || stall == .expiry
        let script = MusicStream.PlayerScript(session: stallsPlayer ? scripts : session)
        var guests: [String] = []
        let player = harness.player
        player.volume = 0
        player.transport.nativeQuality = { .auto }
        player.transport.resolveAudio = { id, low in
            let start = ContinuousClock.now
            return try await client.audioStream(videoID: id, low: low, script: script) { videoID, _ in
                #expect(ContinuousClock.now - start < .seconds(6))
                guests.append(videoID)
                return TestFixtures.audioStream(url)
            }
        }
        await player.play(videoId: "song")
        let endpoint = stallsPlayer ? "player" : "iframe_api"
        try #require(await eventually { StalledAudioRequest.state.withLock { $0 == .loading(endpoint) } })
        if stall == .expiry {
            client.transport.authService.sessionExpired()
            auth.sessionExpired()
            try #require(await eventually { guests == ["song"] && StalledAudioRequest.state.withLock { $0 == .cancelled } })
        }
        if stall == .stop {
            await player.stop()
        } else {
            try #require(await eventually(timeout: .seconds(8)) { player.isPlaying })
            #expect(player.nativeAudio?.stream == TestFixtures.audioStream(url))
        }
        #expect(await eventually { StalledAudioRequest.state.withLock { $0 == .cancelled } })
        #expect(guests == (stall == .stop ? [] : ["song"]))
        #expect(harness.web.loads.isEmpty && (accounts.currentAccount == nil) == (stall == .expiry))
    }

    @Test("A change of account or loss of verification during the index request discards the stream")
    func accountDuringIndex() async throws {
        let indexed = Mutex<(@Sendable () -> Void)?>(nil)
        let session = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            guard url.path == "/audio" else { return try Self.scriptResponse(request) }
            indexed.withLock { $0?() }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 206, httpVersion: nil, headerFields: nil))
            return (response, Self.header())
        }
        defer { MockURLProtocol.reset(session: session) }
        let server = InnerTubeServer { _ in
            (200, MusicStreamTests.response([Self.format(141, ["url": "https://rr1.googlevideo.com/audio"])]))
        }
        let client = try await server.client(authenticated: true, identity: .verified)
        let auth = client.transport.authService
        let script = MusicStream.PlayerScript(session: session)
        let solver = MusicStream.Solver(session: session)
        #expect(await client.accountAudioStream(videoID: "song", script: script, solver: solver) != nil)
        for replacement in [ChannelSelection.selected(.brand("other"), .verified), .selected(.primary, .unconfirmed)] {
            auth.publish(.selected(.primary, .verified))
            indexed.withLock { $0 = { Task { @MainActor in auth.publish(replacement) } } }
            #expect(await client.accountAudioStream(videoID: "song", script: script, solver: solver) == nil)
            #expect(auth.channelSelection == replacement)
        }
    }

    @Test("Account audio is requested only for a verified account that has not been served ads")
    func accountBoundary() async throws {
        let scripts = MockURLProtocol.makeMockSession { try Self.scriptResponse($0) }
        defer { MockURLProtocol.reset(session: scripts) }
        let script = MusicStream.PlayerScript(session: scripts)
        let solver = MusicStream.Solver(session: scripts)
        let server = InnerTubeServer { request in
            var body = MusicStreamTests.response([Self.format(140, ["url": .string(Self.address)])]).object
            body["videoDetails"] = ["videoId": request.body["videoId"], "isLiveContent": false]
            body["adPlacements"] = request.body["videoId"].string == "ads" ? [["adPlacementRenderer": [:]]] : .null
            return (200, .object(body))
        }
        #expect(try await server.client().accountAudioStream(videoID: "song", script: script, solver: solver) == nil)
        let client = try await server.client(authenticated: true)
        #expect(await client.accountAudioStream(videoID: "song", script: script, solver: solver) == nil)
        let auth = client.transport.authService
        auth.publish(.selected(.primary, .unconfirmed))
        #expect(await client.accountAudioStream(videoID: "song", script: script, solver: solver) == nil)
        #expect(server.requests.isEmpty)
        auth.publish(.selected(.primary, .verified))
        #expect(await client.accountAudioStream(videoID: "song", script: script, solver: solver) == nil)
        #expect(await client.accountAudioStream(videoID: "ads", script: script, solver: solver) == nil)
        #expect(await client.accountAudioStream(videoID: "song", script: script, solver: solver) == nil)
        auth.publish(.selected(.brand("other"), .verified))
        #expect(await client.accountAudioStream(videoID: "ads", script: script, solver: solver) == nil)
        auth.publish(.selected(.primary, .verified))
        #expect(await client.accountAudioStream(videoID: "song", script: script, solver: solver) == nil)
        #expect(server.requests.map { $0.body["videoId"].string } == ["song", "ads", "ads"])
        #expect(server.requests.first?.body["playbackContext", "contentPlaybackContext", "signatureTimestamp"].int == 20802)
    }
}

private final class StalledAudioRequest: URLProtocol {
    enum State: Equatable { case idle, loading(String), cancelled }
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
        Self.state.withLock { $0 = .loading(self.request.url?.lastPathComponent ?? "") }
    }

    override func stopLoading() {
        Self.state.withLock { $0 = .cancelled }
    }
}
