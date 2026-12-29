import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct SearchResponseParserTests {
    @Test("Direct item-section search roots preserve server order")
    func directItemSectionRootPreservesServerOrder() {
        let response = SearchResponseParser.parse(SearchPages.directItems)

        #expect(response.allItems.map(\.id) == [
            "song-direct-song-video",
            "album-MPREdirect-album",
        ])
    }

    @Test("Tabbed mixed search preserves order and first-occurrence identity")
    func tabbedMixedSearchPreservesOrderAndDeduplicates() {
        let response = SearchResponseParser.parse(SearchPages.tabbedMixed)

        #expect(response.allItems.map(\.id) == [
            "profile-UCtop-profile",
            "video-official-source-video",
            "podcast-MPSPPfixture-show",
            "episode-fixture-episode-video",
            "playlist-VLfixture-playlist",
        ])
        #expect(response.videos.first?.title == "Official Source Video")
        #expect(!response.allItems.contains { $0.videoId == "menu-only-video" })
    }

    @Test("Top Result browse semantics win and nested official-source video parses")
    func topResultBrowseSemanticsWinOverWatchFallbacks() throws {
        let response = SearchResponseParser.parse(SearchPages.tabbedMixed)

        let profile = try #require(response.profiles.first)
        #expect(profile.id == "UCtop-profile")
        #expect(profile.subtitle == "42K subscribers")

        let video = try #require(response.videos.first)
        #expect(video.videoId == "official-source-video")
        #expect(video.musicVideoType == .officialSourceMusic)
        #expect(video.videoAvailability == .available)
    }

    @Test("Mixed search parses podcast shows and episodes")
    func mixedSearchParsesPodcastShowsAndEpisodes() throws {
        let response = SearchResponseParser.parse(SearchPages.tabbedMixed)

        let show = try #require(response.podcastShows.first)
        #expect(show.id == "MPSPPfixture-show")
        #expect(show.author == "Fixture Network")

        let episode = try #require(response.podcastEpisodes.first)
        #expect(episode.id == "fixture-episode-video")
        #expect(episode.showTitle == "Fixture Podcast")
        #expect(episode.showBrowseId == "MPSPPfixture-show")
        #expect(episode.publishedDate == "Jul 18, 2026")
        #expect(episode.duration == "42:10")
        #expect(episode.durationSeconds == 2530)
    }

    @Test("First-page search reads shelf-level next continuation")
    func firstPageReadsShelfNextContinuation() {
        let response = SearchResponseParser.parse(SearchPages.tabbedMixed)

        #expect(response.continuationToken == "sanitized-next-page-token")
    }

    @Test("Audiobook page types remain semantically distinct from albums")
    func audiobookPageTypeParses() {
        let endpoint: JSON = ["browseEndpoint": ["browseId": "MPREb_audiobook", "browseEndpointContextSupportedConfigs": [
            "browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_AUDIOBOOK"],
        ]]]
        let row = InnerTubeFixtures.responsiveRow(
            endpoint: endpoint,
            columns: [InnerTubeFixtures.runs("Fixture Audiobook"), InnerTubeFixtures.runs("Audiobook", " • ", "Fixture Narrator")]
        )
        let data: JSON = ["contents": ["sectionListRenderer": ["contents": [["itemSectionRenderer": ["contents": [row]]]]]]]

        let response = SearchResponseParser.parse(data)

        #expect(response.allItems.map(\.id) == ["audiobook-MPREb_audiobook"])
        #expect(response.audiobooks.map(\.title) == ["Fixture Audiobook"])
        #expect(response.audiobooks.map(\.artistsDisplay) == ["Fixture Narrator"])
        #expect(response.albums.isEmpty)
    }

    @Test("Top Result watch destinations parse from title, onTap, and thumbnail overlay")
    func topResultWatchEndpointSourcesParse() {
        let response = SearchResponseParser.parse(SearchPages.topResultWatchEndpoints)

        #expect(response.videos.map(\.videoId) == [
            "title-endpoint-video",
            "on-tap-video",
            "thumbnail-overlay-video",
        ])
        #expect(response.videos.map(\.musicVideoType) == [
            .omv,
            .ugc,
            .officialSourceMusic,
        ])
    }

    @Test("First-page shelves accept reload and continuation-item tokens")
    func firstPageReadsAlternateShelfContinuationCarriers() {
        let reload: JSON = ["reloadContinuationData": ["continuation": "sanitized-reload-token"]]
        let item: JSON = ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "sanitized-item-token"]]]]
        let reloadResponse = SearchResponseParser.parse(Self.shelf(contents: [], continuations: [reload]))
        let itemResponse = SearchResponseParser.parse(Self.shelf(contents: [item], continuations: []))

        #expect(reloadResponse.continuationToken == "sanitized-reload-token")
        #expect(itemResponse.continuationToken == "sanitized-item-token")
    }

    @Test("Music shelf continuations preserve order, identity, and next token")
    func musicShelfContinuationParsesOrderedItems() {
        let shelf: JSON = ["musicShelfContinuation": ["contents": .array(SearchPages.continuationItems)]]
        let response = SearchResponseParser.parseContinuation(["continuationContents": shelf])

        #expect(response.allItems.map(\.id) == [
            "song-continuation-song",
            "profile-UCcontinuation-profile",
        ])
        #expect(response.songs.first?.title == "Continuation Song")
        #expect(response.videos.isEmpty)
        #expect(response.continuationToken == "sanitized-continuation-item-token")
    }

    @Test(
        "Action-envelope continuations preserve order, identity, and next token",
        arguments: [
            ("onResponseReceivedActions", "appendContinuationItemsAction"),
            ("onResponseReceivedCommands", "reloadContinuationItemsCommand"),
            ("onResponseReceivedEndpoints", "appendContinuationItemsAction"),
        ]
    )
    func actionEnvelopeContinuationParsesOrderedItems(
        envelopeKey: String,
        commandKey: String
    ) {
        let actions: [JSON] = SearchPages.continuationItems.map { item in [commandKey: ["continuationItems": [item]]] }

        let response = SearchResponseParser.parseContinuation([envelopeKey: .array(actions)])

        #expect(response.allItems.map(\.id) == [
            "song-continuation-song",
            "profile-UCcontinuation-profile",
        ])
        #expect(response.continuationToken == "sanitized-continuation-item-token")
    }

    @Test("Playlist IDs in watch endpoints retain playlist semantics")
    func playlistWatchEndpointsPreserveSemantics() {
        let response = SearchResponseParser.parse(SearchPages.playlistWatchEndpoints)

        #expect(response.playlists.map(\.id) == ["RDradio-watch", "VMplaylist-action"])
        #expect(response.albums.map(\.id) == ["MPREcanonical-album"])
        #expect(response.videos.isEmpty)
    }

    @Test("Later flex columns contribute ordered metadata")
    func laterFlexColumnsContributeMetadata() {
        let columns = ["Third Column Album", "Album", "2026"].map { InnerTubeFixtures.runs($0) }
        let row = InnerTubeFixtures.responsiveRow(endpoint: ["browseEndpoint": ["browseId": "MPREthird-column"]], columns: columns)
        let response = SearchResponseParser.parse(SearchPages.page([InnerTubeFixtures.shelf([row], key: "itemSectionRenderer")]))

        #expect(response.albums.first?.year == "2026")
    }

    private static func shelf(contents: [JSON], continuations: [JSON]) -> JSON {
        ["contents": ["sectionListRenderer": ["contents": [["musicShelfRenderer": ["contents": .array(contents), "continuations": .array(continuations)]]]]]]
    }
}

private enum SearchPages {
    private typealias Make = InnerTubeFixtures

    static func page(_ sections: [JSON]) -> JSON {
        ["contents": ["sectionListRenderer": ["contents": .array(sections)]]]
    }

    private static func watch(_ videoId: String, _ videoType: String) -> JSON {
        let config: JSON = ["watchEndpointMusicConfig": ["musicVideoType": .string("MUSIC_VIDEO_TYPE_\(videoType)")]]
        return ["watchEndpoint": ["videoId": .string(videoId), "watchEndpointMusicSupportedConfigs": config]]
    }

    private static func browse(_ id: String, _ pageType: String) -> JSON {
        Make.browseRun("", id: id, pageType: pageType)["navigationEndpoint"]
    }

    private static func metadata(_ kind: String, _ run: JSON, _ rest: String...) -> JSON {
        let runs: [JSON] = [["text": .string(kind)], ["text": " • "], run] + rest.map { ["text": .string($0)] }
        return ["runs": .array(runs)]
    }

    private static func card(_ title: JSON, _ subtitle: JSON, _ extra: [String: JSON]) -> JSON {
        ["musicCardShelfRenderer": .object(["title": ["runs": [title]], "subtitle": subtitle].merging(extra) { $1 })]
    }

    private static func overlay(_ endpoint: JSON) -> JSON {
        let button: JSON = ["musicPlayButtonRenderer": ["playNavigationEndpoint": endpoint]]
        return ["musicItemThumbnailOverlayRenderer": ["content": button]]
    }

    static var directItems: JSON {
        let artist = Make.browseRun("Fixture Artist", id: "UCfixture-artist")
        let song = Make.row(
            "direct-song-video", "Direct Song", columns: [self.metadata("Song", artist)],
            extra: ["navigationEndpoint": self.watch("direct-song-video", "ATV")]
        )
        let album = Make.responsiveRow(
            endpoint: self.browse("MPREdirect-album", "MUSIC_PAGE_TYPE_ALBUM"),
            columns: [Make.runs("Direct Album"), self.metadata("Album", artist)]
        )
        return self.page([Make.shelf([song, album], key: "itemSectionRenderer")])
    }

    static var tabbedMixed: JSON {
        let playlist = Make.responsiveRow(
            endpoint: self.browse("VLfixture-playlist", "MUSIC_PAGE_TYPE_PLAYLIST"),
            columns: [Make.runs("Fixture Playlist"), Make.runs("Playlist", " • ", "Fixture Curator", " • ", "12 songs")]
        )
        let next: JSON = [["nextContinuationData": ["continuation": "sanitized-next-page-token"]]]
        return ["contents": ["tabbedSearchResultsRenderer": Make.sectionList([
            self.topProfile,
            Make.shelf([self.show, self.episode, self.duplicateSong], key: "itemSectionRenderer"),
            Make.shelf([playlist], extra: ["continuations": next]),
        ])]]
    }

    private static var topProfile: JSON {
        let video = Make.responsiveRow(
            endpoint: self.watch("official-source-video", "OFFICIAL_SOURCE_MUSIC"),
            columns: [Make.runs("Official Source Video"), self.metadata("Video", Make.browseRun("Fixture Artist", id: "UCfixture-video-artist"))],
            extra: ["menu": ["menuRenderer": ["items": [Make.row("menu-only-video", "Must Not Parse")]]]]
        )
        return self.card(
            Make.browseRun("Top Profile", id: "UCtop-profile", pageType: "MUSIC_PAGE_TYPE_USER_CHANNEL"),
            Make.runs("Profile", " • ", "42K subscribers"),
            [
                "onTap": ["innertubeCommand": self.watch("top-profile-play-action", "OMV")],
                "thumbnailOverlay": self.overlay(self.watch("top-profile-overlay-action", "OMV")),
                "contents": [video],
            ]
        )
    }

    private static let showPage = "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE"

    private static var show: JSON {
        Make.responsiveRow(
            endpoint: self.browse("MPSPPfixture-show", self.showPage),
            columns: [Make.runs("Fixture Podcast"), Make.runs("Podcast", " • ", "Fixture Network")]
        )
    }

    private static var episode: JSON {
        let title: JSON = ["text": "Fixture Episode", "navigationEndpoint": ["browseEndpoint": ["browseId": "MPEDfixture-episode"]]]
        let show = Make.browseRun("Fixture Podcast", id: "MPSPPfixture-show", pageType: self.showPage)
        return Make.responsiveRow(
            endpoint: self.watch("fixture-episode-video", "PODCAST_EPISODE"),
            columns: [["runs": [title]], self.metadata("Episode", show, " • ", "Jul 18, 2026", " • ", "42:10")]
        )
    }

    private static var duplicateSong: JSON {
        Make.row(
            "official-source-video", "Duplicate Audio Form", columns: [Make.runs("Song", " • ", "Fixture Artist")],
            extra: ["navigationEndpoint": self.watch("official-source-video", "ATV")]
        )
    }

    static var continuationItems: [JSON] {
        [
            Make.row(
                "continuation-song", "Continuation Song", columns: [Make.runs("Song", " • ", "Continuation Artist")],
                extra: ["navigationEndpoint": self.watch("continuation-song", "ATV")]
            ),
            Make.responsiveRow(
                endpoint: self.browse("UCcontinuation-profile", "MUSIC_PAGE_TYPE_USER_CHANNEL"),
                columns: [Make.runs("Continuation Profile"), Make.runs("Profile", " • ", "900 subscribers")]
            ),
            Make.responsiveRow(
                endpoint: self.watch("continuation-song", "OMV"),
                columns: [Make.runs("Duplicate Continuation Video"), Make.runs("Video")]
            ),
            Make.continuationItem("sanitized-continuation-item-token"),
        ]
    }

    static var topResultWatchEndpoints: JSON {
        let titled: JSON = ["text": "Title Endpoint Video", "navigationEndpoint": self.watch("title-endpoint-video", "OMV")]
        return self.page([
            self.card(titled, Make.runs("Video", " • ", "Fixture Artist"), [:]),
            self.card(["text": "On Tap Video"], Make.runs("Video", " • ", "Fixture Creator"), [
                "onTap": ["innertubeCommand": self.watch("on-tap-video", "UGC")],
            ]),
            self.card(["text": "Thumbnail Overlay Video"], Make.runs("Video", " • ", "Fixture Label"), [
                "thumbnailOverlay": self.overlay(self.watch("thumbnail-overlay-video", "OFFICIAL_SOURCE_MUSIC")),
            ]),
        ])
    }

    static var playlistWatchEndpoints: JSON {
        let album: JSON = [
            "text": "Canonical Album",
            "navigationEndpoint": ["watchPlaylistEndpoint": ["playlistId": "VMalbum-context"]],
        ]
        return self.page([
            self.card(["text": "Radio Watch"], Make.runs("Playlist"), [
                "onTap": ["watchEndpoint": ["videoId": "radio-preview", "playlistId": "RDradio-watch"]],
            ]),
            self.card(["text": "Playlist Action"], Make.runs("Playlist"), [
                "navigationEndpoint": ["watchPlaylistEndpoint": ["playlistId": "VMplaylist-action"]],
            ]),
            self.card(album, Make.runs("Album"), ["navigationEndpoint": ["browseEndpoint": ["browseId": "MPREcanonical-album"]]]),
        ])
    }
}
