import Testing
@testable import Kaset

@Suite("Subtitle artist extraction")
struct ParsingHelpersArtistExtractionRegressionTests {
    private static func names(_ runs: JSON...) -> [String] {
        MusicItemParser.subtitleArtists(["subtitle": ["runs": .array(runs)]]).map(\.name)
    }

    private static func link(_ text: String, _ browseId: String) -> JSON {
        ["text": .string(text), "navigationEndpoint": ["browseEndpoint": ["browseId": .string(browseId)]]]
    }

    private static let bullet: JSON = ["text": " • "]

    @Test("Counts and durations alone are not artists", arguments: ["1 view", "1 play", "1 subscriber", "1 episode", "No views", "4:29"])
    func rejectsMetadataWithoutAnArtist(_ value: String) {
        #expect(Self.names(["text": "Video"], Self.bullet, ["text": .string(value)]).isEmpty)
    }

    @Test("Plain names that contain engagement words are kept")
    func keepsEngagementWordNames() {
        #expect(Self.names(["text": "Fair Play"], ["text": " & "], ["text": "A View"]) == ["Fair Play", "A View"])
    }

    @Test("Extraction stops before localized trailing metadata")
    func stopsBeforeLocalizedMetadata() {
        let names = Self.names(
            ["text": "Vídeo"], Self.bullet, ["text": "Artista sin enlace"], ["text": " & "], ["text": "A View"],
            Self.bullet, ["text": "1,2 M de visualizaciones"]
        )
        #expect(names == ["Artista sin enlace", "A View"])
    }

    @Test(
        "Localized single labels before an unlinked artist are skipped",
        arguments: ["Single", "أغنية منفردة", "Sencillo", "Singel", "Singolo", "싱글", "Singiel", "Сингл", "Tekli"]
    )
    func skipsLocalizedSingleLabels(_ label: String) {
        let names = Self.names(
            ["text": .string(label)], Self.bullet, ["text": "Fixture Creator"], Self.bullet, ["text": "1,2 M de visualizaciones"]
        )
        #expect(names == ["Fixture Creator"])
    }

    @Test("Unlinked co-artists beside a linked artist are kept")
    func keepsUnlinkedCoArtists() {
        let names = Self.names(Self.link("Primary", "UCprimary"), ["text": " & "], ["text": "Featured"], Self.bullet, ["text": "1.2M views"])
        #expect(names == ["Primary", "Featured"])
    }

    @Test("Bullet-delimited metadata is not a co-artist")
    func dropsBulletDelimitedMetadata() {
        #expect(Self.names(Self.link("Primary", "UCprimary"), Self.bullet, ["text": "Album Name"], Self.bullet, ["text": "2026"]) == ["Primary"])
    }

    @Test("Metadata-looking names with artist endpoints are kept")
    func keepsLinkedMetadataLookingNames() {
        #expect(Self.names(Self.link("2002", "UCyear"), Self.bullet, Self.link("2:54", "UCduration")) == ["2002", "2:54"])
    }

    @Test("Album endpoints are not artists")
    func rejectsAlbumEndpoints() {
        let album = InnerTubeFixtures.browseRun("Album Name", id: "MPREalbum", pageType: "MUSIC_PAGE_TYPE_ALBUM")
        #expect(Self.names(album, Self.bullet, ["text": "455M plays"]).isEmpty)
    }
}
