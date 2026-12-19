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

    @Test("The file index becomes a byte-range playlist with the real segment lengths")
    func playlist() throws {
        func bytes(_ value: Int, _ count: Int) -> [UInt8] {
            (0 ..< count).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
        let name = Array("sidx".utf8)
        let index = bytes(56, 4) + name + bytes(0, 4) + bytes(1, 4) + bytes(1000, 4) + bytes(0, 4) + bytes(4, 4) + bytes(0, 2) + bytes(2, 2)
            + bytes(300, 4) + bytes(10000, 4) + bytes(0, 4) + bytes(200, 4) + bytes(2500, 4) + bytes(0, 4)
        let header = Data(bytes(16, 4) + Array("ftyp".utf8) + bytes(0, 8) + index)
        let url = try #require(URL(string: "https://rr1.googlevideo.com/videoplayback?n=a"))
        let expected = """
        #EXTM3U
        #EXT-X-VERSION:8
        #EXT-X-DEFINE:NAME="file",VALUE="https://rr1.googlevideo.com/videoplayback?n=a"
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
        #expect(MusicStream.playlist(header, url: url) == expected)
        #expect(MusicStream.playlist(header.prefix(60), url: url) == nil)
        #expect(MusicStream.playlist(Data(bytes(16, 4) + Array("ftyp".utf8) + bytes(0, 8)), url: url) == nil)
        #expect(MusicStream.playlist(Data(bytes(0, 4) + name + bytes(0, 60)), url: url) == nil)
    }

    @Test("The bundled solver loads, and an unreadable player script falls back without requesting the file")
    func unreadableScript() async throws {
        #expect(MusicStream.Solver.source("yt.solver.lib.min")?.isEmpty == false)
        #expect(MusicStream.Solver.source("yt.solver.core.min")?.isEmpty == false)
        let requests = Mutex(0)
        let session = MockURLProtocol.makeMockSession { request in
            requests.withLock { $0 += 1 }
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            let frame = "var scriptUrl = 'https:\\/\\/www.youtube.com\\/s\\/player\\/0a1b2c3d\\/www-widgetapi.vflset\\/www-widgetapi.js';"
            return (response, Data((url.path == "/iframe_api" ? frame : "a={signatureTimestamp:20802}").utf8))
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
    @Test("Account audio is requested only for a verified account that has not been served ads")
    func accountBoundary() async throws {
        let scripts = MockURLProtocol.makeMockSession { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            let frame = "var scriptUrl = 'https:\\/\\/www.youtube.com\\/s\\/player\\/0a1b2c3d\\/www-widgetapi.vflset\\/www-widgetapi.js';"
            return (response, Data((url.path == "/iframe_api" ? frame : "a={signatureTimestamp:20802}").utf8))
        }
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
        client.transport.accountVerified = { false }
        #expect(await client.accountAudioStream(videoID: "song", script: script, solver: solver) == nil)
        #expect(server.requests.isEmpty)
        client.transport.accountVerified = nil
        #expect(await client.accountAudioStream(videoID: "song", script: script, solver: solver) == nil)
        #expect(await client.accountAudioStream(videoID: "ads", script: script, solver: solver) == nil)
        #expect(await client.accountAudioStream(videoID: "song", script: script, solver: solver) == nil)
        #expect(server.requests.map(\.endpoint) == ["player", "player"])
        #expect(server.requests.first?.body["playbackContext", "contentPlaybackContext", "signatureTimestamp"].int == 20802)
    }
}
