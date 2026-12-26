import Foundation
import Testing
@testable import Kaset

@Suite("YouTube chapters", .tags(.model))
struct YouTubeChapterTests {
    private static func renderer(_ title: String, at seconds: Int) -> JSON {
        ["chapterRenderer": ["title": ["simpleText": .string(title)], "timeRangeStartMillis": .number(Double(seconds * 1000))]]
    }

    @Test("Chapters know their video and end even when the page does not say")
    func parsedChaptersAreComplete() {
        let chapters = WatchNextParser.chapters(["chapters": [Self.renderer("Intro", at: 0), Self.renderer("Main", at: 60)]], videoId: "a")
        #expect(chapters.map(\.videoId) == ["a", "a"])
        #expect(chapters.map(\.endTime) == [60, nil])
    }

    @Test("Exactly one chapter contains any time, and the last one runs to the end of the video")
    func contains() {
        let chapters = WatchNextParser.chapters(["chapters": [Self.renderer("Intro", at: 0), Self.renderer("Main", at: 60)]], videoId: "a")
        #expect(chapters.filter { $0.contains(59.9) }.map(\.title) == ["Intro"])
        #expect(chapters.filter { $0.contains(60) }.map(\.title) == ["Main"])
        #expect(chapters.filter { $0.contains(10000) }.map(\.title) == ["Main"])
    }

    @Test("An end that is before its start or past the next chapter is not kept")
    func timelineResolvesEnds() {
        let chapter = { (title: String, start: TimeInterval, end: TimeInterval?) in
            YouTubeChapter(videoId: "a", title: title, startTime: start, endTime: end)
        }
        let timeline = YouTubeChapter.timeline([
            chapter("Last", 200, 200), chapter("Gap", 0, 50), chapter("Overlap", 100, 250), chapter("Same start", 200, 300),
        ])
        #expect(timeline.map(\.title) == ["Gap", "Overlap", "Last"])
        #expect(timeline.map(\.endTime) == [50, 200, nil])
    }
}
