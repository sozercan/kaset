import Foundation
import Testing
@testable import Kaset
@testable import MusicStream

@Suite("Signed-in native streams")
struct PlayerScriptTests {
    private let cipher = "url=https%3A%2F%2Fmedia.googlevideo.com%2Ftrack%3Fa%3D%252F%26n%3Dsample&sp=sig&s=test"
    private let mime: JSON = "audio/mp4; codecs=\"mp4a.40.2\""

    private func response(_ formats: JSON) throws -> Data {
        let response: JSON = [
            "playabilityStatus": ["status": "OK"], "videoDetails": ["videoId": "song", "isLiveContent": false],
            "streamingData": ["adaptiveFormats": formats],
        ]
        return try response.data()
    }

    @Test("Only web playback resolves protected URL fields, preserving signed query bytes")
    func resolved() async throws {
        let data = try self.response([
            ["mimeType": self.mime, "signatureCipher": .string(self.cipher), "bitrate": 260],
            ["mimeType": self.mime, "url": "https://media.googlevideo.com/direct", "bitrate": 50],
        ])
        #expect(try MusicStream.parse(data, videoID: "song", low: false).bitrate == 50)
        let low = try await MusicStream.resolveAccount(data, videoID: "song", low: true) { _ in
            Issue.record("Direct audio does not require JavaScript")
            throw MusicStream.Failure.playerScript
        }
        #expect(low.url.lastPathComponent == "direct")
        let high = try await MusicStream.resolveAccount(data, videoID: "song", low: false) { challenge in
            #expect(challenge.signature == "test")
            #expect(challenge.n == "sample")
            return .init(signature: "a+b", n: "new&value")
        }
        #expect(high.bitrate == 260)
        #expect(high.url.absoluteString == "https://media.googlevideo.com/track?a=%2F&n=new%26value&sig=a%2Bb")
        let direct = try await MusicStream.resolveAccount(data, videoID: "song", low: false) { _ in throw MusicStream.Failure.playerScript }
        #expect(direct.bitrate == 50)
    }

    @Test("The script never runs for DRM, an untrusted host, a mismatched recording or an unexpected signature field")
    func invalid() async throws {
        let data = try self.response([
            ["mimeType": self.mime, "signatureCipher": .string(self.cipher), "bitrate": 260, "drmFamilies": ["mock"]],
            ["mimeType": self.mime, "signatureCipher": .string(self.cipher.replacingOccurrences(of: "googlevideo.com", with: "example.com")), "bitrate": 200],
            ["mimeType": self.mime, "signatureCipher": .string(self.cipher.replacingOccurrences(of: "sp=sig", with: "sp=other")), "bitrate": 80],
        ])
        for id in ["song", "another"] {
            await #expect(throws: id == "song" ? MusicStream.Failure.noAAC : .unavailable) {
                try await MusicStream.resolveAccount(data, videoID: id, low: false) { _ in
                    Issue.record("Unexpected script invocation")
                    throw MusicStream.Failure.playerScript
                }
            }
        }
    }

    @Test("An incomplete script result fails closed for both direct and wrapped media")
    func incomplete() async throws {
        let data = try self.response([["mimeType": self.mime, "url": "https://media.googlevideo.com/test?n=value", "bitrate": 50]])
        await #expect(throws: MusicStream.Failure.playerScript) {
            try await MusicStream.resolveAccount(data, videoID: "song", low: false) { input in
                #expect(input.signature == nil)
                return .init(signature: nil, n: input.n)
            }
        }
        let media = try #require(StreamURL(direct: nil, cipher: self.cipher, web: true))
        #expect(throws: MusicStream.Failure.playerScript) { try media.applying(.init(signature: nil, n: "updated")) }
    }

    @Test("The bundled solver invokes both functions in an isolated JavaScriptCore context")
    func script() throws {
        let source = "_result.sig = s => s + '1'; _result.n = n => n + '2';"
        let input = StreamURL.Challenge(signature: "example", n: "sample")
        let result = try PlayerScript.evaluate(source: source, prepared: true, input: input)
        #expect(result.solution.signature == "example1")
        #expect(result.solution.n == "sample2")
        #expect(result.prepared == nil)
        #expect(throws: MusicStream.Failure.playerScript) {
            try PlayerScript.evaluate(source: "invalid script", prepared: false, input: input)
        }
        #expect(throws: MusicStream.Failure.playerScript) {
            try PlayerScript.evaluate(source: "", prepared: true, input: input)
        }
    }

    @Test("Only versioned Music player paths are considered")
    func scriptPath() throws {
        let path = "/s/player/123abc/player_ias.vflset/en_US/base.js"
        #expect(try PlayerScript.path(in: "<script src=\"\(path)\">") == path)
        for invalid in ["/base.js", "/s/player/123/../base.js", "/s/player/123/a/other.js"] {
            #expect(throws: MusicStream.Failure.playerScript) { try PlayerScript.path(in: invalid) }
        }
    }
}
