import Foundation
import Testing
@testable import Kaset

@Suite("YouTubeCommentTimestamps")
struct YouTubeCommentTimestampsTests {
    private static func times(_ text: String, duration: TimeInterval? = nil) -> [TimeInterval] {
        YouTubeCommentTimestamps.matches(in: text, videoDuration: duration).map(\.time)
    }

    @Test("Timestamps are found in every common form", arguments: [
        ("13:45", [825]),
        ("0:07 wow", [7]),
        ("2:10: the drop\n1:02:03: outro", [130, 3723]),
        ("Best part is at 1:02:03!", [3723]),
        ("75:30 is the encore", [4530]),
        ("(2:15) [3:20]", [135, 200]),
        ("1:00-1:30, 2:00/2:30", [60, 90, 120, 150]),
        ("13:45'te gülmekten öldüm", [825]),
        ("13:45te koptum", [825]),
        ("在13:45笑死", [825]),
        ("3:45 am I the only one who noticed", [225]),
        ("0:10 intro\n4:05 drop", [10, 245]),
    ] as [(String, [TimeInterval])])
    func findsTimestamps(text: String, expected: [TimeInterval]) {
        #expect(Self.times(text) == expected)
    }

    @Test("Other text with colons and clock times is left alone", arguments: [
        "no timestamps here",
        "ratio 3:1",
        "12:75",
        "1:75:30",
        "1:2:03",
        "12:34:56:78",
        "1234:56",
        "v2:30",
        "woke up at 5:30pm",
        "woke up at 5:30 PM",
        "woke up at 5:30 a.m.",
        "woke up at 5:30 P.M.",
    ])
    func ignoresOtherText(text: String) {
        #expect(Self.times(text).isEmpty)
    }

    @Test("Times at or past the end of the video are not linked")
    func respectsVideoDuration() {
        #expect(Self.times("0:00", duration: 0).isEmpty)
        #expect(Self.times("0:00", duration: 0.25) == [0])
        #expect(Self.times("1:00 2:00 13:45", duration: 120) == [60])
        #expect(Self.times("1:00 2:00 13:45", duration: nil) == [60, 120, 825])
    }

    @Test("Only the timestamps become links, and the text is unchanged")
    func linksOnlyTimestamps() {
        let text = "Intro 0:10 😂 then 1:02:03 🎉"
        let segments = YouTubeCommentTimestamps.segments(of: text, videoDuration: nil)
        let links = segments.filter { $0.link != nil }

        #expect(segments.map(\.text).joined() == text)
        #expect(links.map(\.text) == ["0:10", "1:02:03"])
        #expect(links.compactMap(\.link).compactMap(YouTubeCommentTimestamps.time(from:)) == [10, 3723])
    }

    @Test("Text without timestamps stays in one piece")
    func keepsPlainTextWhole() {
        let segments = YouTubeCommentTimestamps.segments(of: "Great video!", videoDuration: nil)
        #expect(segments == [.init(text: "Great video!", link: nil)])
    }

    @Test("Links that are not timestamps are not handled")
    func ignoresOtherLinks() throws {
        let url = try #require(URL(string: "https://www.youtube.com/watch?v=test-video&t=10"))
        #expect(YouTubeCommentTimestamps.time(from: url) == nil)
    }
}
