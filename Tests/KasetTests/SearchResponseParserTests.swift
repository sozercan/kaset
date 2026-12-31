import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct SearchResponseParserTests {
    @Test("Direct item-section search roots preserve server order")
    func directItemSectionRootPreservesServerOrder() throws {
        let data = try TestFixtures.json("search_direct_item_section")

        let response = SearchResponseParser.parse(data)

        #expect(response.allItems.map(\.id) == [
            "song-direct-song-video",
            "album-MPREdirect-album",
        ])
    }

    @Test("Tabbed mixed search preserves order and first-occurrence identity")
    func tabbedMixedSearchPreservesOrderAndDeduplicates() throws {
        let data = try TestFixtures.json("search_tabbed_mixed")

        let response = SearchResponseParser.parse(data)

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
        let data = try TestFixtures.json("search_tabbed_mixed")

        let response = SearchResponseParser.parse(data)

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
        let data = try TestFixtures.json("search_tabbed_mixed")

        let response = SearchResponseParser.parse(data)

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
    func firstPageReadsShelfNextContinuation() throws {
        let data = try TestFixtures.json("search_tabbed_mixed")

        let response = SearchResponseParser.parse(data)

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
    func topResultWatchEndpointSourcesParse() throws {
        let data = try TestFixtures.json("search_top_result_watch_endpoints")

        let response = SearchResponseParser.parse(data)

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
    func musicShelfContinuationParsesOrderedItems() throws {
        let data = try TestFixtures.json("search_music_shelf_continuation")

        let response = SearchResponseParser.parseContinuation(data)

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
    ) throws {
        let fixture = try TestFixtures.json("search_music_shelf_continuation")
        let items = fixture["continuationContents", "musicShelfContinuation", "contents"].array
        let actions: [JSON] = items.map { item in [commandKey: ["continuationItems": [item]]] }

        let response = SearchResponseParser.parseContinuation([envelopeKey: .array(actions)])

        #expect(response.allItems.map(\.id) == [
            "song-continuation-song",
            "profile-UCcontinuation-profile",
        ])
        #expect(response.continuationToken == "sanitized-continuation-item-token")
    }

    @Test("Playlist IDs in watch endpoints retain playlist semantics")
    func playlistWatchEndpointsPreserveSemantics() throws {
        let data = try TestFixtures.json("search_playlist_watch_endpoints")

        let response = SearchResponseParser.parse(data)

        #expect(response.playlists.map(\.id) == ["RDradio-watch", "VMplaylist-action"])
        #expect(response.albums.map(\.id) == ["MPREcanonical-album"])
        #expect(response.videos.isEmpty)
    }

    @Test("Later flex columns contribute ordered metadata")
    func laterFlexColumnsContributeMetadata() throws {
        let data = try TestFixtures.json("search_later_flex_columns")

        let response = SearchResponseParser.parse(data)

        #expect(response.albums.first?.year == "2026")
    }

    private static func shelf(contents: [JSON], continuations: [JSON]) -> JSON {
        ["contents": ["sectionListRenderer": ["contents": [["musicShelfRenderer": ["contents": .array(contents), "continuations": .array(continuations)]]]]]]
    }
}
