import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct PlaylistAuthorParsingTests {
    @Test("Extracts a linked creator from structured runs")
    func extractsLinkedCreator() {
        let linkedRuns: [JSON] = [
            ["text": "Playlist"],
            ["text": " • "],
            [
                "text": "DJ Nova",
                "navigationEndpoint": [
                    "browseEndpoint": [
                        "browseId": "UCcreator123",
                        "browseEndpointContextSupportedConfigs": [
                            "browseEndpointContextMusicConfig": [
                                "pageType": "MUSIC_PAGE_TYPE_USER_CHANNEL",
                            ],
                        ],
                    ],
                ],
            ],
            ["text": " • "],
            ["text": "42 şarkı"],
        ]

        let linked = MusicItemParser.playlistAuthor(runs: linkedRuns)
        #expect(linked?.name == "DJ Nova")
        #expect(linked?.id == "UCcreator123")
        #expect(linked?.hasNavigableId == true)
    }

    @Test("Extracts creator from structured runs while dropping localized counts")
    func extractsCreatorWithoutLocalizedCounts() {
        #expect(Self.author("Playlist", " • ", "Kaset Curated", " • ", "120 canciones")?.name == "Kaset Curated")
        #expect(Self.author("Playlist", " • ", "25 曲") == nil)
        #expect(Self.author("Playlist", " • ", "DJ 123", " • ", "42 songs")?.name == "DJ 123")
        #expect(Self.author("Playlist", " • ", "123 Records", " • ", "42 songs")?.name == "123 Records")
        #expect(Self.author("Playlist", " • ", "123 Records")?.name == "123 Records")
        #expect(Self.author("Lista de reproducción", " • ", "1,2 mil canciones") == nil)
        #expect(Self.author("Lista de reproducción", " • ", "1\u{202F}234 canciones") == nil)
    }

    @Test("Handles embedded separators, localized CJK playlist labels, and artist carousel playlists")
    func handlesEmbeddedSeparatorsAndLocalizedLabels() {
        #expect(Self.author("Playlist · Kaset Curated · 120 canciones")?.name == "Kaset Curated")
    }

    @Test("Normalizes mixed run boundaries while preserving creator punctuation")
    func normalizesMixedRunBoundaries() {
        #expect(Self.author("Playlist", " • ", "Kaset Curated · 120 canciones")?.name == "Kaset Curated")
        #expect(Self.author("Playlist · Kaset Curated", " • ", "120 canciones")?.name == "Kaset Curated")
        #expect(Self.author("Playlist · DJ · Nova", " • ", "120 canciones")?.name == "DJ · Nova")
    }

    @Test("Handles punctuated creators and localized CJK playlist labels")
    func handlesPunctuatedCreatorsAndLocalizedLabels() {
        #expect(Self.author("DJ · Nova", " • ", "42 songs")?.name == "DJ · Nova")
        #expect(Self.author("DJ · Nova")?.name == "DJ · Nova")
        #expect(Self.author("プレイリスト", " • ", "25 曲") == nil)
        #expect(Self.author("プレイリスト", " • ", "DJ Haru", " • ", "25 曲")?.name == "DJ Haru")
        #expect(Self.author("播放列表", " • ", "18 首歌曲") == nil)
        #expect(Self.author("歌单", " • ", "Studio Lin")?.name == "Studio Lin")
    }

    @Test("Normalizes legacy flattened playlist author names")
    func normalizesLegacyFlattenedAuthorNames() {
        let legacyFlattened = ParsingHelpers.normalizedLegacyPlaylistAuthorName("Test User • 145 songs")
        #expect(legacyFlattened == "Test User")
        #expect(ParsingHelpers.normalizedLegacyPlaylistAuthorName("DJ · Nova") == "DJ · Nova")
        #expect(ParsingHelpers.normalizedLegacyPlaylistAuthorName("DJ · Nova • 145 songs") == "DJ · Nova")
        #expect(ParsingHelpers.normalizedLegacyPlaylistAuthorName("Playlist • DJ · Nova • 145 songs") == "DJ · Nova")
        #expect(ParsingHelpers.normalizedLegacyPlaylistAuthorName("Playlist • 25 曲") == nil)
    }

    @Test("Artist carousel playlists with count-only subtitles have no author")
    func artistCarouselPlaylistsDropCountOnlyAuthors() throws {
        let detail = ArtistParser.parseArtistDetail(Self.artistResponse, artistId: "UCartist1")
        let playlist = try #require(
            detail.orderedSections.flatMap { section -> [Playlist] in
                if case let .playlists(playlists) = section.content {
                    return playlists
                }
                return []
            }.first
        )
        #expect(playlist.author == nil)
    }

    private static func author(_ texts: String...) -> Artist? {
        MusicItemParser.playlistAuthor(runs: texts.map { ["text": .string($0)] })
    }

    private static let artistResponse: JSON = [
        "header": [
            "musicImmersiveHeaderRenderer": [
                "title": ["runs": [["text": "Sample Artist"]]],
            ],
        ],
        "contents": [
            "singleColumnBrowseResultsRenderer": [
                "tabs": [[
                    "tabRenderer": [
                        "content": [
                            "sectionListRenderer": [
                                "contents": [[
                                    "musicCarouselShelfRenderer": [
                                        "header": [
                                            "musicCarouselShelfBasicHeaderRenderer": [
                                                "title": ["runs": [["text": "Featured on"]]],
                                            ],
                                        ],
                                        "contents": [[
                                            "musicTwoRowItemRenderer": [
                                                "title": ["runs": [["text": "Japanese Mix"]]],
                                                "subtitle": ["runs": [
                                                    ["text": "Playlist"],
                                                    ["text": " • "],
                                                    ["text": "25 曲"],
                                                ]],
                                                "navigationEndpoint": [
                                                    "browseEndpoint": [
                                                        "browseId": "VLPLartistcarousel1",
                                                    ],
                                                ],
                                            ],
                                        ]],
                                    ],
                                ]],
                            ],
                        ],
                    ],
                ]],
            ],
        ],
    ]
}
