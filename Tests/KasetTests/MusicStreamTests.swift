import Foundation
import MusicStream
import Testing
@testable import Kaset

@Suite(.tags(.service))
struct MusicStreamTests {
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
        #expect(throws: MusicStream.Failure.self) { try MusicStream.parse(JSON.object(response).data(), videoID: "song", low: false) }
    }
}
