import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct LibraryContentParserTests {
    private typealias Make = InnerTubeFixtures
    private typealias Parser = LibraryContentParser

    private static func endpoint(_ id: String, pageType: String? = nil) -> JSON {
        let config: JSON = pageType.map { ["browseEndpointContextMusicConfig": ["pageType": .string($0)]] } ?? .null
        return ["browseEndpoint": ["browseId": .string(id), "browseEndpointContextSupportedConfigs": config]]
    }

    private static func likeMenu(_ target: String) -> JSON {
        ["menuRenderer": ["items": [["toggleMenuServiceItemRenderer": ["toggledServiceEndpoint": ["likeEndpoint": ["target": ["playlistId": .string(target)]]]]]]]]
    }

    private static func twoRow(_ id: String, _ title: String, subtitle: JSON = .null, pageType: String? = nil, extra: [String: JSON] = [:]) -> JSON {
        let renderer: [String: JSON] = ["title": Make.runs(title), "subtitle": subtitle, "navigationEndpoint": Self.endpoint(id, pageType: pageType)]
        return ["musicTwoRowItemRenderer": .object(renderer.merging(extra) { $1 })]
    }

    private static func album(_ id: String, artist: String = "Artist", year: String = "2026") -> JSON {
        self.twoRow(id, "Album \(id)", subtitle: Make.runs("Album", " • ", artist, " • ", year), pageType: "MUSIC_PAGE_TYPE_ALBUM")
    }

    private static func responsive(_ id: String, _ columns: [JSON], pageType: String? = nil, extra: [String: JSON] = [:]) -> JSON {
        let flex = columns.map { JSON.object(["musicResponsiveListItemFlexColumnRenderer": ["text": $0]]) }
        let renderer: [String: JSON] = ["navigationEndpoint": Self.endpoint(id, pageType: pageType), "flexColumns": .array(flex)]
        return ["musicResponsiveListItemRenderer": .object(renderer.merging(extra) { $1 })]
    }

    private static func next(_ token: String?) -> [String: JSON] {
        token.map { ["continuations": [["nextContinuationData": ["continuation": .string($0)]]]] } ?? [:]
    }

    private static func grid(_ items: [JSON], next token: String? = nil) -> JSON {
        ["gridRenderer": .object(["items": .array(items)].merging(self.next(token)) { $1 })]
    }

    private static func page(_ sections: [JSON], loggedIn: String? = nil) -> JSON {
        let params: JSON = .array([["key": "logged_in", "value": .string(loggedIn ?? "")], ["key": "browse_id", "value": "FEmusic_liked_albums"]])
        let context: JSON = loggedIn == nil ? .null : ["serviceTrackingParams": [["params": params]]]
        return .object(Make.browsePage(sections: sections).object.merging(["responseContext": context]) { $1 })
    }

    private static let gridAlbum = Self.twoRow(
        "MPREGRID",
        "Grid Album",
        subtitle: ["runs": [["text": "Album"], ["text": " • "], Make.browseRun("Grid Album Artist", id: "UCGRIDALBUMARTIST"), ["text": " • "], ["text": "2024"]]],
        pageType: "MUSIC_PAGE_TYPE_ALBUM",
        extra: ["menu": Self.likeMenu("OLAKGRID")]
    )

    private static let shelfAlbum = Self.responsive(
        "MPRESHELF",
        [Make.runs("Shelf Album"), ["runs": [Make.browseRun("Shelf Album Artist", id: "UCSHELFALBUMARTIST"), ["text": " • "], ["text": "2023"]]]],
        pageType: "MUSIC_PAGE_TYPE_ALBUM",
        extra: ["menu": Self.likeMenu("OLAKSHELF")]
    )

    private static let mixedLibrary = Self.page([
        Self.grid([
            Self.twoRow("VLGRID", "Grid Playlist", subtitle: Make.runs("Grid Curator")),
            Self.gridAlbum,
            Self.twoRow("MPLAUCGRIDARTIST", "Grid Artist"),
            Self.twoRow("MPSPPGRID", "Grid Podcast", subtitle: Make.runs("Grid Host")),
        ]),
        Make.shelf([
            Self.responsive("VLSHELF", [Make.runs("Shelf Playlist"), Make.runs("Shelf Curator")]),
            Self.shelfAlbum,
            Self.responsive("MPLAUCSHELFARTIST", [Make.runs("Shelf Artist")]),
            Self.responsive("MPSPPSHELF", [Make.runs("Shelf Podcast"), Make.runs("Shelf Host")]),
        ]),
    ])

    @Test
    func parsesMixedGridAndShelfContent() {
        let content = Parser.parseLibraryContent(Self.mixedLibrary)
        #expect(content.playlists.map(\.id) == ["VLGRID", "VLSHELF"])
        #expect(content.playlists.map(\.author?.name) == ["Grid Curator", "Shelf Curator"])
        #expect(content.albums.map(\.id) == ["MPREGRID", "MPRESHELF"])
        #expect(content.albums.map(\.artistsDisplay) == ["Grid Album Artist", "Shelf Album Artist"])
        #expect(content.albums.map(\.year) == ["2024", "2023"])
        #expect(content.albums.map(\.libraryTargetId) == ["OLAKGRID", "OLAKSHELF"])
        #expect(content.artists.map(\.name) == ["Grid Artist", "Shelf Artist"])
        #expect(content.podcastShows.map(\.id) == ["MPSPPGRID", "MPSPPSHELF"])
        #expect(content.podcastShows.map(\.author) == ["Grid Host", "Shelf Host"])
        #expect(Parser.parseLibraryAlbumsPage(Self.mixedLibrary).albums == content.albums)
    }

    @Test
    func libraryArtistsStripPrefixAndDeduplicate() {
        let artists = Parser.parseLibraryArtists(Self.mixedLibrary)
        #expect(artists.map(\.id) == ["UCGRIDARTIST", "UCSHELFARTIST"])
        let duplicates = Self.page([Make.shelf([
            Self.responsive("MPLAUCDUPLICATE", [Make.runs("Duplicate Artist")]),
            Self.responsive("UCDUPLICATE", [Make.runs("Duplicate Artist")]),
        ])])
        #expect(Parser.parseLibraryArtists(duplicates).map(\.id) == ["UCDUPLICATE"])
    }

    @Test
    func libraryPlaylistDeleteEligibility() {
        let delete: JSON = ["menuRenderer": ["items": [["menuNavigationItemRenderer": ["navigationEndpoint": ["deletePlaylistEndpoint": ["playlistId": "VL-owned"]]]]]]]
        let json = Self.page([Self.grid([Self.twoRow("VL-owned", "Owned", extra: ["menu": delete]), Self.twoRow("VL-saved", "Saved")])])
        #expect(Parser.parseLibraryContent(json).playlists.map(\.canDelete) == [true, false])
    }

    @Test
    func mergesKeepDedicatedOrderAndDropFallbackDuplicates() {
        let playlist = { (id: PlaylistID, title: String) in Playlist(id: id, title: title, description: nil, thumbnailURL: nil, trackCount: nil) }
        let playlists = Parser.mergedLibraryPlaylists(
            dedicated: [playlist("PLCREATED", "Dedicated"), playlist("VLPLSAVED", "Saved")],
            fallback: [playlist("VLPLCREATED", "Fallback"), playlist("VLLANDINGONLY", "Landing")]
        )
        #expect(playlists.map(\.title) == ["Dedicated", "Saved", "Landing"])
        let albums = Parser.mergedLibraryAlbums(
            dedicated: [TestFixtures.makeAlbum(id: "MPRE-a", title: "Dedicated")],
            fallback: [TestFixtures.makeAlbum(id: "MPRE-a", title: "Fallback"), TestFixtures.makeAlbum(id: "MPRE-b", title: "Other")]
        )
        #expect(albums.map(\.title) == ["Dedicated", "Other"])
    }

    @Test
    func albumsPageReadsContinuationsAcrossShelves() {
        let first = Parser.parseLibraryAlbumsPage(Self.page([Self.grid([Self.album("MPREINITIAL", artist: "Initial Artist", year: "2022")], next: "albums-page-2")]))
        #expect(first.albums.map(\.artistsDisplay) == ["Initial Artist"])
        #expect(first.albums.map(\.year) == ["2022"])
        #expect(first.nextPages == ["albums-page-2"])
        #expect(first.isRecognized)
        let shelves = Self.page([
            Make.shelf([Self.responsive("VLPLAYLIST", [Make.runs("Playlist")])]),
            Make.shelf([Self.responsive("MPREONE", [Make.runs("One"), Make.runs("Album", " • ", "Artist")], pageType: "MUSIC_PAGE_TYPE_ALBUM")], extra: Self.next("one-next")),
            Make.shelf([Self.responsive("MPRETWO", [Make.runs("Two"), Make.runs("Album", " • ", "Artist")], pageType: "MUSIC_PAGE_TYPE_ALBUM")], extra: Self.next("two-next")),
        ])
        let aggregated = Parser.parseLibraryAlbumsPage(shelves)
        #expect(aggregated.albums.map(\.id) == ["MPREONE", "MPRETWO"])
        #expect(aggregated.nextPages == ["one-next", "two-next"])
        #expect(aggregated.isRecognized)
    }

    @Test
    func emptyTrustedShelfAndResponsiveRowsAreRecognized() {
        let empty = Parser.parseLibraryAlbumsPage(Self.page([Make.shelf([])], loggedIn: "1"))
        #expect(empty.albums.isEmpty && empty.isRecognized)
        let shelf = Parser.parseLibraryAlbumsPage(Self.page([Make.shelf([Self.shelfAlbum])], loggedIn: "1"))
        #expect(shelf.albums.map(\.id) == ["MPRESHELF"] && shelf.isRecognized)
        let grid = Parser.parseLibraryAlbumsPage(Self.page([Self.grid([Self.shelfAlbum])]))
        #expect(grid.albums.map(\.id) == ["MPRESHELF"] && grid.isRecognized)
    }

    static let continuationFormats: [JSON] = [
        ["continuationContents": ["gridContinuation": .object(["items": [Self.album("MPRENEXT")]].merging(Self.next("token")) { $1 })]],
        ["continuationContents": ["musicShelfContinuation": ["contents": [Self.album("MPRENEXT"), Make.continuationItem("token")]]]],
        ["onResponseReceivedActions": [["appendContinuationItemsAction": ["continuationItems": [Self.album("MPRENEXT"), Make.continuationItem("token")]]]]],
        ["continuationContents": ["musicShelfContinuation": ["contents": [
            Self.album("MPRENEXT"),
            ["continuationItemRenderer": ["continuationEndpoint": ["commandExecutorCommand": ["commands": [["continuationCommand": ["token": "token"]]]]]]],
        ]]]],
    ]

    @Test(arguments: Self.continuationFormats)
    func albumContinuationFormats(json: JSON) {
        let page = Parser.parseLibraryAlbumsContinuation(json)
        #expect(page.albums.map(\.id) == ["MPRENEXT"])
        #expect(page.nextPages == ["token"])
        #expect(page.isRecognized)
    }

    static let malformedSentinel: JSON = ["continuationItemRenderer": ["continuationEndpoint": ["commandExecutorCommand": [:]]]]
    static let malformedNext: [String: JSON] = ["continuations": [["nextContinuationData": [:]]]]

    static let partialPages: [(JSON, Bool)] = [
        (["continuationContents": ["musicShelfContinuation": ["contents": [Self.album("MPREPARSED"), Self.malformedSentinel]]]], true),
        (["continuationContents": ["gridContinuation": .object(["items": [Self.album("MPREPARSED")]].merging(Self.malformedNext) { $1 })]], true),
        (Self.page([.object(["gridRenderer": .object(["items": [Self.album("MPREPARSED")]].merging(Self.malformedNext) { $1 })])]), false),
        (Self.page([Self.grid([Self.album("MPREPARSED"), Self.malformedSentinel])]), false),
        (Self.page([Self.grid([Self.album("MPREPARSED"), ["unknownRenderer": [:]]])]), false),
    ]

    @Test(arguments: Self.partialPages)
    func malformedOrUnknownItemsMarkPagePartial(json: JSON, isContinuation: Bool) {
        let page = isContinuation ? Parser.parseLibraryAlbumsContinuation(json) : Parser.parseLibraryAlbumsPage(json)
        #expect(page.albums.map(\.id) == ["MPREPARSED"])
        #expect(page.nextPages.isEmpty)
        #expect(!page.isRecognized)
    }

    static let rejectedPages: [JSON] = [
        ["contents": ["singleColumnBrowseResultsRenderer": ["tabs": [["tabRenderer": [:]]]]]],
        Self.page([["itemSectionRenderer": ["contents": [["messageRenderer": ["button": ["buttonRenderer": ["navigationEndpoint": ["signInEndpoint": [:]]]]]]]]]], loggedIn: "0"),
        Self.page([Self.grid([["unknownRenderer": [:]]])]),
    ]

    @Test(arguments: Self.rejectedPages)
    func unrecognizedAlbumPagesAreRejected(json: JSON) {
        let page = Parser.parseLibraryAlbumsPage(json)
        #expect(page.albums.isEmpty)
        #expect(!page.isRecognized)
    }
}
