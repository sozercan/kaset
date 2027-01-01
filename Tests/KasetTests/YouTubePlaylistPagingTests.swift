import AppKit
import SwiftUI
import Testing
@testable import Kaset

@Suite("YouTube playlist paging", .tags(.parser))
@MainActor
struct YouTubePlaylistPagingTests {
    private let client = MockYouTubeClient()

    private static func lockup(_ id: String) -> JSON {
        ["lockupViewModel": [
            "contentType": "LOCKUP_CONTENT_TYPE_VIDEO", "contentId": .string(id),
            "metadata": ["lockupMetadataViewModel": ["title": ["content": "Video"]]],
        ]]
    }

    private static func continuationItem(_ token: String) -> JSON {
        ["continuationItemViewModel": [
            "trigger": "CONTINUATION_TRIGGER_ON_ITEM_SHOWN",
            "continuationCommand": ["innertubeCommand": ["continuationCommand": [
                "token": .string(token), "request": "CONTINUATION_REQUEST_TYPE_BROWSE",
            ]]],
        ]]
    }

    private static func firstPage(_ items: [JSON]) -> JSON {
        ["contents": ["twoColumnBrowseResultsRenderer": ["tabs": [["tabRenderer": ["content": ["sectionListRenderer": ["contents": [
            ["itemSectionRenderer": ["contents": .array(items)]],
            self.continuationItem("suggestions"),
        ]]]]]]]]]
    }

    private static func laterPage(_ items: [JSON]) -> JSON {
        [
            "contents": ["twoColumnBrowseResultsRenderer": ["tabs": [["tabRenderer": ["selected": true]]]]],
            "onResponseReceivedActions": [["appendContinuationItemsAction": ["continuationItems": .array(items)]]],
            "panels": [["engagementPanelSectionListRenderer": ["content": ["sectionListRenderer": ["contents": [
                ["itemSectionRenderer": ["contents": [
                    ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "comments"]]]],
                ]]],
            ]]]]]],
        ]
    }

    private func makeLoader(firstPage next: String?) -> YouTubeLoader<YouTubePlaylistDetail> {
        self.client.playlistDetail = YouTubePlaylistDetail(
            playlist: YouTubePlaylist(playlistId: "PLtest", title: "Long playlist"),
            videos: MockYouTubeClient.makeVideos(count: 2),
            next: next
        )
        return YouTubeLoader(playlistId: "PLtest", client: self.client)
    }

    @Test("The first page continues with the video list's cursor, not the suggestions cursor after it")
    func firstPageCursor() {
        let detail = YouTubeFeedParser.playlist(
            Self.firstPage([Self.lockup("a"), Self.lockup("b"), Self.continuationItem("page-2")]), playlistId: "PLtest"
        )
        #expect(detail.videos.map(\.videoId) == ["a", "b"])
        #expect(detail.next == "page-2")
    }

    @Test("A playlist that fits on one page ignores the suggestions cursor")
    func singlePage() {
        let detail = YouTubeFeedParser.playlist(Self.firstPage([Self.lockup("a")]), playlistId: "PLtest")
        #expect(detail.videos.map(\.videoId) == ["a"])
        #expect(detail.next == nil)
    }

    @Test("A later page yields its videos and the next cursor")
    func laterPageCursor() {
        let page = YouTubeFeedParser.continuation(Self.laterPage([Self.lockup("c"), Self.continuationItem("page-3")])).page
        #expect(page.items.map(\.videoId) == ["c"])
        #expect(page.next == "page-3")
    }

    @Test("The last page ends the playlist even when it has no videos", arguments: [["d"], []])
    func lastPage(ids: [String]) {
        let page = YouTubeFeedParser.continuation(Self.laterPage(ids.map(Self.lockup))).page
        #expect(page.items.map(\.videoId) == ids)
        #expect(page.next == nil)
    }

    @Test("Loading more appends each page once and stops at the end")
    func loadsEveryPage() async {
        let loader = self.makeLoader(firstPage: "page-2")
        self.client.continuations = [
            "page-2": Page(items: MockYouTubeClient.makeVideos(count: 3), next: "page-3"),
            "page-3": Page(items: MockYouTubeClient.makeVideos(count: 1, prefix: "last")),
        ]

        await loader.load()
        for _ in 0 ..< 4 {
            await loader.loadMore()
        }

        #expect(loader.value?.videos.map(\.videoId) == ["video-0", "video-1", "video-2", "last-0"])
        #expect(loader.value?.playlist.title == "Long playlist")
        #expect(loader.next == nil)
        #expect(self.client.calls == ["playlist(PLtest)", "continuation(page-2)", "continuation(page-3)"])
    }

    @Test("A repeated cursor ends paging")
    func repeatedCursor() async {
        let loader = self.makeLoader(firstPage: "page-2")
        self.client.continuations = [
            "page-2": Page(items: MockYouTubeClient.makeVideos(count: 1, prefix: "second"), next: "page-3"),
            "page-3": Page(items: MockYouTubeClient.makeVideos(count: 1, prefix: "third"), next: "page-2"),
        ]

        await loader.load()
        for _ in 0 ..< 4 {
            await loader.loadMore()
        }

        #expect(loader.value?.videos.map(\.videoId) == ["video-0", "video-1", "second-0", "third-0"])
        #expect(loader.next == nil)
        #expect(self.client.calls("continuation") == ["continuation(page-2)", "continuation(page-3)"])
    }

    @Test("A failed page keeps the loaded videos and ends paging")
    func failedPage() async {
        let loader = self.makeLoader(firstPage: "page-2")
        self.client.errors["continuation(page-2)"] = URLError(.timedOut)

        await loader.load()
        await loader.loadMore()
        await loader.loadMore()

        #expect(loader.state == .loaded)
        #expect(loader.value?.videos.map(\.videoId) == ["video-0", "video-1"])
        #expect(loader.next == nil)
        #expect(self.client.calls("continuation") == ["continuation(page-2)"])
    }

    @Test("The playlist page loads the next page when the first has no videos to show")
    func emptyFirstPage() async {
        self.client.playlistDetail = YouTubePlaylistDetail(
            playlist: YouTubePlaylist(playlistId: "PLtest", title: "Shorts first"), videos: [], next: "page-2"
        )
        self.client.continuations = ["page-2": Page(items: MockYouTubeClient.makeVideos(count: 1))]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NavigationStack { YouTubePlaylistDetailView(playlistId: "PLtest", client: self.client) })
        window.orderFrontRegardless()
        defer { window.close() }

        #expect(await eventually { self.client.calls == ["playlist(PLtest)", "continuation(page-2)"] })
    }
}
