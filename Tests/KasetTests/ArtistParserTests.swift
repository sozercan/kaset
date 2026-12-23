import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct ArtistParserTests {
    private static func text(_ value: String) -> JSON {
        ["runs": [["text": .string(value)]]]
    }

    private static func browse(_ id: String, _ pageType: String) -> JSON {
        ["browseEndpoint": [
            "browseId": .string(id),
            "browseEndpointContextSupportedConfigs": ["browseEndpointContextMusicConfig": ["pageType": .string(pageType)]],
        ]]
    }

    private static func twoRow(_ id: String, title: String, subtitle: String, pageType: String) -> JSON {
        ["musicTwoRowItemRenderer": [
            "title": self.text(title),
            "subtitle": self.text(subtitle),
            "navigationEndpoint": self.browse(id, pageType),
        ]]
    }

    private static func page(header: JSON, sections: [JSON]) -> JSON {
        ["header": ["musicImmersiveHeaderRenderer": header], "contents": ["singleColumnBrowseResultsRenderer": ["tabs": [
            ["tabRenderer": ["content": ["sectionListRenderer": ["contents": .array(sections)]]]],
        ]]]]
    }

    private static func songRow(_ videoId: String, explicit: Bool = false, greyedOut: Bool = false) -> JSON {
        var renderer: [String: JSON] = [
            "playlistItemData": ["videoId": .string(videoId)],
            "flexColumns": [["musicResponsiveListItemFlexColumnRenderer": ["text": Self.text("Song \(videoId)")]]],
        ]
        if explicit {
            renderer["badges"] = [["musicInlineBadgeRenderer": ["icon": ["iconType": "MUSIC_EXPLICIT_BADGE"]]]]
        }
        if greyedOut {
            renderer["musicItemRendererDisplayPolicy"] = "MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT"
        }
        return ["musicResponsiveListItemRenderer": .object(renderer)]
    }

    private static func carousel(_ title: String, _ items: [JSON], more: JSON? = nil) -> JSON {
        var header: [String: JSON] = ["title": self.text(title)]
        header["moreContentButton"] = more.map { ["buttonRenderer": ["navigationEndpoint": $0]] }
        return ["musicCarouselShelfRenderer": [
            "header": ["musicCarouselShelfBasicHeaderRenderer": .object(header)],
            "contents": .array(items),
        ]]
    }

    private static func syntheticPage() -> JSON {
        let header: JSON = [
            "title": Self.text("Test Artist"),
            "monthlyListenerCount": Self.text(" 12.3M monthly audience "),
            "subscriptionButton": ["subscribeButtonRenderer": ["channelId": "UCchannel", "subscribed": true]],
            "startRadioButton": ["buttonRenderer": ["navigationEndpoint": ["watchPlaylistEndpoint": ["playlistId": "RDEMmix"]]]],
            "thumbnail": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [["url": "https://example.com/a.jpg"]]]]],
        ]
        let songs: JSON = ["musicShelfRenderer": [
            "title": Self.text("Top songs"),
            "contents": [Self.songRow("v1", explicit: true), Self.songRow("v2", greyedOut: true)],
            "bottomEndpoint": ["browseEndpoint": ["browseId": "VLsongs", "params": "songs-params"]],
        ]]
        return Self.page(header: header, sections: [
            songs,
            Self.carousel("Albums", [
                Self.twoRow("MPRE1", title: "Album", subtitle: "2024", pageType: "MUSIC_PAGE_TYPE_ALBUM"),
                Self.twoRow("OLAK1", title: "Olak", subtitle: "2023", pageType: "MUSIC_PAGE_TYPE_ALBUM"),
            ]),
            Self.carousel("Featured on", [Self.twoRow("VLfeatured", title: "Playlist", subtitle: "Editorial", pageType: "MUSIC_PAGE_TYPE_PLAYLIST")]),
            Self.carousel("Fans might also like", [
                Self.twoRow("UCsimilar", title: "Similar", subtitle: "24.9M monthly audience", pageType: "MUSIC_PAGE_TYPE_ARTIST"),
                Self.twoRow("UCprofile", title: "Profile", subtitle: "Profile", pageType: "MUSIC_PAGE_TYPE_USER_CHANNEL"),
            ]),
        ])
    }

    @Test("Header, top songs and carousels parse in response order")
    func syntheticArtistPage() {
        let data = Self.syntheticPage()

        let detail = ArtistParser.parseArtistDetail(data, artist: Artist(id: "UCchannel", name: "Known"))

        #expect(detail.name == "Test Artist")
        #expect(detail.channelId == "UCchannel")
        #expect(detail.isSubscribed)
        #expect(detail.monthlyAudience == "12.3M monthly audience")
        #expect(detail.mixPlaylistId == "RDEMmix")
        #expect(detail.thumbnailURL?.absoluteString == "https://example.com/a.jpg")
        #expect(detail.songs.map(\.videoId) == ["v1", "v2"])
        #expect(detail.songs.map(\.isExplicit) == [true, false])
        #expect(detail.songs.map(\.isPlayable) == [true, false])
        #expect(detail.songsBrowseId == "VLsongs")
        #expect(detail.songsParams == "songs-params")
        #expect(detail.sections.map(\.title) == ["Albums", "Featured on", "Fans might also like"])
        #expect(Self.albums(detail.sections).map(\.id) == ["MPRE1", "OLAK1"])
        guard case let .artists(artists) = detail.sections.last?.content else {
            Issue.record("Expected artist section")
            return
        }
        #expect(artists.first?.subtitle == "24.9M monthly audience")
        #expect(artists.map(\.profileKind) == [.artist, .profile])
    }

    @Test("Each shelf keeps its own See all link, whatever the language of its title")
    func shelvesOwnTheirLinks() {
        let single = { (id: String) in
            Self.twoRow(id, title: "Song", subtitle: "シングル", pageType: "MUSIC_PAGE_TYPE_ALBUM")
        }
        let playlist = Self.twoRow("VLPL1", title: "Mix", subtitle: "プレイリスト", pageType: "MUSIC_PAGE_TYPE_PLAYLIST")
        let detail = ArtistParser.parseArtistDetail(Self.page(header: ["title": Self.text("Artist")], sections: [
            Self.carousel("アルバム", [Self.twoRow("MPRE1", title: "Album", subtitle: "2026年", pageType: "MUSIC_PAGE_TYPE_ALBUM")], more: Self.browse("MPADalbums", "MUSIC_PAGE_TYPE_ARTIST_DISCOGRAPHY")),
            Self.carousel("シングルと EP", [single("MPRE2")], more: Self.browse("MPADsingles", "MUSIC_PAGE_TYPE_ARTIST_DISCOGRAPHY")),
            Self.carousel("Featured on", [playlist], more: Self.browse("VLfeatured", "MUSIC_PAGE_TYPE_PLAYLIST")),
            Self.carousel("Playlists by Artist", [playlist], more: Self.browse("UCartist", "MUSIC_PAGE_TYPE_ARTIST")),
        ]), artist: Artist(id: "UCartist", name: "Known"))

        #expect(detail.sections.map(\.title) == ["アルバム", "シングルと EP", "Featured on", "Playlists by Artist"])
        #expect(Self.albums(detail.sections).map(\.kind) == [nil, .single])
        let links = detail.sections.map { section -> String? in
            switch section.more {
            case let .discography(destination): destination.endpoint.browseId
            case let .collection(collection): collection.playlist?.id.browseID
            default: nil
            }
        }
        #expect(links == ["MPADalbums", "MPADsingles", "VLfeatured", nil])
    }

    private static func albums(_ sections: [ArtistDetailSection]) -> [Album] {
        sections.flatMap { section -> [Album] in
            guard case let .albums(albums) = section.content else { return [] }
            return albums
        }
    }

    @Test("An empty page falls back to the requested artist")
    func emptyPage() {
        let detail = ArtistParser.parseArtistDetail([:], artist: Artist(id: "MPLAother", name: "Known"))
        #expect(detail.name == "Known")
        #expect(detail.channelId == nil)
        #expect(detail.songs.isEmpty)
        let profile = Artist(id: "UCx", name: "Known", thumbnailURL: URL(string: "https://example.com/a.jpg"), profileKind: .profile)
        #expect(ArtistParser.parseArtistDetail([:], artist: profile).artist == profile)
        #expect(ArtistParser.parseArtistDetail([:], artist: Artist(id: "UCx", name: "Known")).channelId == "UCx")
    }

    @Test("Artist songs pages read shelf rows and keep playability")
    func artistSongs() {
        let data = Self.page(header: [:], sections: [["musicShelfRenderer": ["contents": [Self.songRow("a"), Self.songRow("b", greyedOut: true)]]]])
        let songs = ArtistParser.parseArtistSongs(data)
        #expect(songs.map(\.videoId) == ["a", "b"])
        #expect(songs.map(\.isPlayable) == [true, false])
        #expect(ArtistParser.parseArtistSongs([:]).isEmpty)
    }

    @Test("Real artist page routes every shelf and captures see-all endpoints")
    func lofiGirlFixture() throws {
        let result = try ArtistParser.parseArtistDetail(TestFixtures.json("artist_lofi_girl"), artist: Artist(id: "UCSJ4gkVC6NrvII8umztf0Ow", name: "Known"))

        #expect(result.name == "Lofi Girl")
        #expect(!result.songs.isEmpty)
        #expect(result.sections.map(\.title) == ["Albums", "Singles & EPs", "Latest episodes", "Podcasts", "Playlists by Lofi Girl", "Fans might also like"])
        let albums = Self.albums(result.sections)
        #expect(albums.map(\.id).count { !$0.isBrowsable } == 0)
        #expect(albums.contains { $0.kind == .single })
        let episodes = result.sections.flatMap { section -> [ArtistEpisode] in
            guard case let .episodes(episodes) = section.content else { return [] }
            return episodes
        }
        #expect(!episodes.filter(\.isLive).isEmpty)
        #expect(episodes.allSatisfy { !$0.videoId.isEmpty && !$0.title.isEmpty })
        #expect(result.sections.filter { $0.more != nil }.map(\.title) == ["Latest episodes"])
        guard case let .artistEpisodes(more) = result.sections.first(where: { $0.more != nil })?.more else {
            Issue.record("Expected an episode list")
            return
        }
        #expect(more.endpoint.browseId.hasPrefix("UC"))
        #expect(more.endpoint.params != nil)
    }

    @Test("Discography and episode grids parse from real payloads")
    func gridFixtures() throws {
        let albums = try ArtistParser.parseArtistDiscography(TestFixtures.json("artist_nirvana_discography"))
        #expect(!albums.isEmpty)
        #expect(albums.allSatisfy { $0.id.isBrowsable && $0.title?.isEmpty == false })

        let episodes = try ArtistParser.parseArtistEpisodesGrid(TestFixtures.json("artist_lofi_girl_episodes_more"))
        #expect(episodes.count >= 50)
        #expect(!episodes.filter(\.isLive).isEmpty)
        #expect(episodes.contains { $0.videoId == "IxPANmjPaek" })
    }
}
