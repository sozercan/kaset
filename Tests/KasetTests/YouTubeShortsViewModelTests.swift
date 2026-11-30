import Foundation
import Testing
@testable import Kaset

@Suite("YouTubeShortsViewModel", .serialized, .tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct YouTubeShortsViewModelTests {
    @Test("Short after returns the next loaded short and nil at the end")
    func shortAfterReturnsNextShort() async {
        let client = MockYouTubeClient()
        client.shorts = MockYouTubeClient.makeVideos(count: 3)
        let sut = YouTubeShortsViewModel(client: client)

        await sut.load()

        #expect(sut.short(after: "video-0")?.videoId == "video-1")
        #expect(sut.short(after: "video-1")?.videoId == "video-2")
        #expect(sut.short(after: "video-2") == nil)
        #expect(sut.short(after: "missing") == nil)
    }
}
