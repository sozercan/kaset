import Foundation
import Testing
@testable import Kaset

@Suite("YouTube loader")
@MainActor
struct YouTubeLoaderTests {
    @Test("Pages merge unique videos and stop when the continuation ends")
    func pagesMergeUniqueVideos() async {
        let pages: [String?: Page<YouTubeVideo>] = [
            nil: Page(items: MockYouTubeClient.makeVideos(count: 2), next: "p2"),
            "p2": Page(items: MockYouTubeClient.makeVideos(count: 3)),
        ]
        let loader = YouTubeLoader<[YouTubeVideo]>(pages: { pages[$0] ?? Page(items: []) })

        await loader.load()
        #expect(loader.next == "p2")
        await loader.loadMore()

        #expect(loader.state == .loaded)
        #expect(loader.value?.map(\.videoId) == ["video-0", "video-1", "video-2"])
        #expect(loader.next == nil)
    }

    @Test("A first-page failure is an error; a paging failure keeps content and ends paging")
    func failures() async {
        var failPage: String?? = .some(nil)
        let loader = YouTubeLoader<[YouTubeVideo]>(pages: { token in
            if failPage == .some(token) {
                throw URLError(.timedOut)
            }
            return Page(items: MockYouTubeClient.makeVideos(count: 1), next: "p2")
        })

        await loader.load()
        guard case .error = loader.state else {
            Issue.record("Expected error state")
            return
        }
        failPage = .some("p2")
        await loader.refresh()
        await loader.loadMore()

        #expect(loader.state == .loaded)
        #expect(loader.value?.count == 1)
        #expect(loader.next == nil)
    }

    @Test("Concurrent loads share one fetch and reset discards in-flight results")
    func singleFlightAndReset() async {
        var calls = 0
        let loader = YouTubeLoader<Int> {
            calls += 1
            await Task.yield()
            return calls
        }

        async let first: Void = loader.load()
        async let second: Void = loader.load()
        _ = await (first, second)
        #expect(calls == 1)
        #expect(loader.value == 1)

        loader.reset()
        #expect(loader.state == .idle)
        #expect(loader.value == nil)
    }
}
