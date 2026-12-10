import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct PlaylistAuthorParsingTests {
    @Test("Extracts creator from structured runs while dropping localized counts")
    func extractsCreatorWithoutLocalizedCounts() {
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

        let plainCreatorRuns: [JSON] = [
            ["text": "Playlist"],
            ["text": " • "],
            ["text": "Kaset Curated"],
            ["text": " • "],
            ["text": "120 canciones"],
        ]
        let plain = MusicItemParser.playlistAuthor(runs: plainCreatorRuns)
        #expect(plain?.name == "Kaset Curated")

        let countOnlyRuns: [JSON] = [
            ["text": "Playlist"],
            ["text": " • "],
            ["text": "25 曲"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: countOnlyRuns) == nil)

        let numericCreatorRuns: [JSON] = [
            ["text": "Playlist"],
            ["text": " • "],
            ["text": "DJ 123"],
            ["text": " • "],
            ["text": "42 songs"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: numericCreatorRuns)?.name == "DJ 123")

        let numericLeadingCreatorRuns: [JSON] = [
            ["text": "Playlist"],
            ["text": " • "],
            ["text": "123 Records"],
            ["text": " • "],
            ["text": "42 songs"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: numericLeadingCreatorRuns)?.name == "123 Records")

        let numericLeadingFinalCreatorRuns: [JSON] = [
            ["text": "Playlist"],
            ["text": " • "],
            ["text": "123 Records"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: numericLeadingFinalCreatorRuns)?.name == "123 Records")

        let magnitudeCountOnlyRuns: [JSON] = [
            ["text": "Lista de reproducción"],
            ["text": " • "],
            ["text": "1,2 mil canciones"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: magnitudeCountOnlyRuns) == nil)

        let narrowSpaceCountOnlyRuns: [JSON] = [
            ["text": "Lista de reproducción"],
            ["text": " • "],
            ["text": "1\u{202F}234 canciones"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: narrowSpaceCountOnlyRuns) == nil)
    }

    @Test("Handles embedded separators, localized CJK playlist labels, and artist carousel playlists")
    func handlesEmbeddedSeparatorsAndLocalizedLabels() {
        let embeddedRun: [JSON] = [
            ["text": "Playlist · Kaset Curated · 120 canciones"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: embeddedRun)?.name == "Kaset Curated")
    }

    @Test("Normalizes mixed run boundaries while preserving creator punctuation")
    func normalizesMixedRunBoundaries() {
        let mixedTrailingCountRuns: [JSON] = [
            ["text": "Playlist"],
            ["text": " • "],
            ["text": "Kaset Curated · 120 canciones"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: mixedTrailingCountRuns)?.name == "Kaset Curated")

        let mixedLeadingLabelRuns: [JSON] = [
            ["text": "Playlist · Kaset Curated"],
            ["text": " • "],
            ["text": "120 canciones"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: mixedLeadingLabelRuns)?.name == "Kaset Curated")

        let mixedPunctuatedRuns: [JSON] = [
            ["text": "Playlist · DJ · Nova"],
            ["text": " • "],
            ["text": "120 canciones"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: mixedPunctuatedRuns)?.name == "DJ · Nova")
    }

    @Test("Handles punctuated creators, localized CJK playlist labels, and artist carousel playlists")
    func handlesLocalizedLabelsAndArtistCarouselPlaylists() throws {
        let punctuatedCreatorRuns: [JSON] = [
            ["text": "DJ · Nova"],
            ["text": " • "],
            ["text": "42 songs"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: punctuatedCreatorRuns)?.name == "DJ · Nova")

        let creatorOnlyPunctuatedRun: [JSON] = [
            ["text": "DJ · Nova"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: creatorOnlyPunctuatedRun)?.name == "DJ · Nova")

        let japaneseCountOnly: [JSON] = [
            ["text": "プレイリスト"],
            ["text": " • "],
            ["text": "25 曲"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: japaneseCountOnly) == nil)

        let japaneseWithCreator: [JSON] = [
            ["text": "プレイリスト"],
            ["text": " • "],
            ["text": "DJ Haru"],
            ["text": " • "],
            ["text": "25 曲"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: japaneseWithCreator)?.name == "DJ Haru")

        let chineseCountOnly: [JSON] = [
            ["text": "播放列表"],
            ["text": " • "],
            ["text": "18 首歌曲"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: chineseCountOnly) == nil)

        let chineseWithCreator: [JSON] = [
            ["text": "歌单"],
            ["text": " • "],
            ["text": "Studio Lin"],
        ]
        #expect(MusicItemParser.playlistAuthor(runs: chineseWithCreator)?.name == "Studio Lin")

        let legacyFlattened = ParsingHelpers.normalizedLegacyPlaylistAuthorName("Test User • 145 songs")
        #expect(legacyFlattened == "Test User")
        #expect(ParsingHelpers.normalizedLegacyPlaylistAuthorName("DJ · Nova") == "DJ · Nova")
        #expect(ParsingHelpers.normalizedLegacyPlaylistAuthorName("DJ · Nova • 145 songs") == "DJ · Nova")
        #expect(ParsingHelpers.normalizedLegacyPlaylistAuthorName("Playlist • DJ · Nova • 145 songs") == "DJ · Nova")
        #expect(ParsingHelpers.normalizedLegacyPlaylistAuthorName("Playlist • 25 曲") == nil)

        let artistResponse: JSON = [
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
        let detail = ArtistParser.parseArtistDetail(artistResponse, artistId: "UCartist1")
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
}
