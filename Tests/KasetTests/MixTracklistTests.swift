import Foundation
import Testing
@testable import Kaset

private struct MixCase: Sendable {
    let titles: [String]
    let source: MixTracklist.Source
    let explicit: Bool
    let count: Int
    let isMix: Bool

    init(_ titles: [String], _ source: MixTracklist.Source, _ explicit: Bool, _ count: Int, _ isMix: Bool) {
        self.titles = titles
        self.source = source
        self.explicit = explicit
        self.count = count
        self.isMix = isMix
    }
}

@Suite(.tags(.model))
struct MixTracklistTests {
    @Test(
        "Splits chapter titles into artist and title",
        arguments: [
            ("Deepbass - Canna (Luigi Tozzi rmx)", "Deepbass|Canna (Luigi Tozzi rmx)"),
            ("Octo Aeterna - Opath - Reprise", "Octo Aeterna|Opath - Reprise"),
            ("A–B - Song", "A–B|Song"),
            ("Untitled Jam", "|Untitled Jam"),
            ("  Skoll  -  Defenestration  ", "Skoll|Defenestration"),
            ("Artist – Title", "Artist|Title"),
            ("Artist—Title", "Artist|Title"),
            ("Artist−Title", "Artist|Title"),
            ("Part-1", "|Part-1"),
            (" - Just A Title", "|Just A Title"),
        ]
    )
    func parseArtistTitle(raw: String, expected: String) {
        let parsed = MixTrackEntry.parseArtistTitle(from: raw)
        #expect(expected == "\(parsed.artist ?? "")|\(parsed.title)")
    }

    @Test(
        "Classifies song mixes and drops navigation labels",
        arguments: [
            MixCase(["A - One", "B - Two"], .chapters, false, 2, false),
            MixCase(["A - One", "B - Two", "C - Three"], .chapters, false, 3, true),
            MixCase(["Intro", "Chapter 2", "Part IV"], .chapters, false, 0, false),
            MixCase(["One", "Two", "Three"], .description, false, 3, false),
            MixCase(["One", "Two", "Three"], .description, true, 3, true),
            MixCase(["A - One", "B - Two", "C - Three", "Four", "Five"], .chapters, false, 5, true),
            MixCase(["A - One", "B - Two", "C - Three", "Four", "Five", "Six", "Seven"], .chapters, false, 7, false),
            MixCase(["Intro", "Chapter Seven", "Bridge Over Water"], .chapters, false, 2, false),
            MixCase(["X - Intro", "Y - Outro", "Z - Chapter 1"], .chapters, false, 3, true),
        ]
    )
    fileprivate func isMix(_ testCase: MixCase) {
        let entries = testCase.titles.enumerated().map { index, title in
            MixTrackEntry(fromChapterTitle: title, startTime: TimeInterval(index) * 60, endTime: nil)
        }
        let list = MixTracklist(videoId: "v", entries: entries, source: testCase.source, hasExplicitTracklistSignal: testCase.explicit)
        #expect(list.entries.count == testCase.count)
        #expect(list.isMix == testCase.isMix)
    }

    @Test("Finds the active entry, respecting explicit end times and gaps")
    func entryAtProgress() {
        let list = Self.tracklist([(0, 100), (120, 200), (200, nil)])
        let titles = [0, 99, 100, 119, 120, 200, 5000].map { list.entry(at: TimeInterval($0))?.title }
        #expect(titles == ["0", "0", nil, nil, "1", "2", "2"])
    }

    @Test("Derives entry durations from end times, next starts, and the video duration")
    func effectiveDuration() {
        let list = Self.tracklist([(0, 100), (100, nil), (200, nil)])
        let durations = list.entries.map { list.effectiveDuration(for: $0, videoDuration: 290) }
        #expect(durations == [100, 100, 90])
        #expect(list.effectiveDuration(for: list.entries[2], videoDuration: nil) == nil)
        #expect(list.knownDurationLowerBound == 200)
    }

    @MainActor
    @Test("Chapter parser clamps overlapping chapters and keeps the final explicit end")
    func chapterEndTimes() async {
        let youTube = MockYouTubeClient()
        youTube.watchNextData = Self.watchNext([(0, 150), (100, nil), (200, 290)])
        let tracklist = await MixTracklistParser(youTubeClient: youTube).parseTracklist(videoId: "mix")
        #expect(tracklist?.entries.map(\.endTime) == [100, 200, 290])
        #expect(tracklist?.source == .chapters)
    }

    @MainActor
    @Test("Parser shares one fetch, caches non-mix results, and retries failures")
    func parserCaching() async {
        let youTube = MockYouTubeClient()
        let parser = MixTracklistParser(youTubeClient: youTube)
        async let first = parser.parseTracklist(videoId: "plain")
        async let second = parser.parseTracklist(videoId: "plain")
        let shared = await [first, second]
        #expect(shared == [nil, nil])
        #expect(await parser.parseTracklist(videoId: "plain") == nil)
        #expect(youTube.getWatchNextCallCount == 1)
        #expect(parser.hasCachedResult(for: "plain"))

        youTube.error = YTMusicError.networkError(underlying: URLError(.notConnectedToInternet))
        #expect(await parser.parseTracklist(videoId: "mix") == nil)
        youTube.error = nil
        youTube.watchNextData = Self.watchNext([(0, nil), (100, nil), (200, nil)])
        #expect(await parser.parseTracklist(videoId: "mix")?.entries.count == 3)
        #expect(youTube.getWatchNextCallCount == 3)
    }

    @MainActor
    @Test("Cancelled waiters leave the shared fetch to the rest, and a retry is not clobbered by the stale fetch", .timeLimit(.minutes(1)))
    func parserCancellation() async {
        let youTube = MockYouTubeClient()
        youTube.watchNextData = Self.watchNext([(0, nil), (100, nil), (200, nil)])
        let gate = AsyncGate()
        youTube.beforeWatchNextReturnByCallCount = { call in
            if call == 1 {
                await gate.wait()
            }
        }
        let parser = MixTracklistParser(youTubeClient: youTube)
        let cancelled = Task { await parser.parseTracklist(videoId: "mix") }
        let kept = Task { await parser.parseTracklist(videoId: "mix") }
        while youTube.getWatchNextCallCount == 0 {
            await Task.yield()
        }
        cancelled.cancel()
        await gate.open()
        #expect(await cancelled.value == nil)
        #expect(await kept.value?.entries.count == 3)
        #expect(youTube.getWatchNextCallCount == 1)

        let staleGate = AsyncGate()
        youTube.beforeWatchNextReturnByCallCount = { call in
            if call == 2 {
                await staleGate.wait()
            }
        }
        let stale = Task { await parser.parseTracklist(videoId: "fresh") }
        while youTube.getWatchNextCallCount == 1 {
            await Task.yield()
        }
        stale.cancel()
        let retry = Task { await parser.parseTracklist(videoId: "fresh") }
        #expect(await retry.value?.entries.count == 3)
        await staleGate.open()
        #expect(await stale.value == nil)
        #expect(youTube.getWatchNextCallCount == 3)
        #expect(await parser.parseTracklist(videoId: "fresh")?.entries.count == 3)
        #expect(youTube.getWatchNextCallCount == 3)
    }

    private static func tracklist(_ spans: [(TimeInterval, TimeInterval?)]) -> MixTracklist {
        let entries = spans.enumerated().map { index, span in
            MixTrackEntry(startTime: span.0, endTime: span.1, title: "\(index)", artist: "Artist")
        }
        return MixTracklist(videoId: "v", entries: entries, source: .chapters)
    }

    private static func watchNext(_ spans: [(TimeInterval, TimeInterval?)]) -> WatchNextData {
        WatchNextData(
            videoTitle: "Mix",
            viewCountText: nil,
            publishedText: nil,
            channel: nil,
            related: [],
            chapters: YouTubeChapter.timeline(spans.enumerated().map { index, span in
                YouTubeChapter(
                    videoId: "mix",
                    title: "Artist \(index) - Track \(index)",
                    startTime: span.0,
                    endTime: span.1,
                    timeText: nil,
                    thumbnailURL: nil
                )
            })
        )
    }
}
