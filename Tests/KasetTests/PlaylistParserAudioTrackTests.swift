import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct PlaylistParserAudioTrackTests {
    private typealias Make = InnerTubeFixtures

    private static func renderer(_ videoId: String, credits: String?, type: String = "MUSIC_VIDEO_TYPE_OMV", label: String = "View song credits") -> JSON {
        let watch: JSON = ["watchEndpoint": ["videoId": .string(videoId), "watchEndpointMusicSupportedConfigs": ["watchEndpointMusicConfig": ["musicVideoType": .string(type)]]]]
        var extra: [String: JSON] = ["overlay": ["musicItemThumbnailOverlayRenderer": ["content": ["musicPlayButtonRenderer": ["playNavigationEndpoint": watch]]]]]
        extra["menu"] = credits.map { Self.menu(label, browseId: $0, pageType: "MUSIC_PAGE_TYPE_TRACK_CREDITS") }
        return Make.row(videoId, "Pink Venom", columns: [Make.runs("BLACKPINK")], extra: extra)
    }

    private static func menu(_ label: String, browseId: String, pageType: String) -> JSON {
        let endpoint: JSON = ["browseEndpoint": ["browseId": .string(browseId), "browseEndpointContextSupportedConfigs": [
            "browseEndpointContextMusicConfig": ["pageType": .string(pageType)],
        ]]]
        return ["menuRenderer": ["items": [["menuNavigationItemRenderer": ["text": Make.runs(label), "navigationEndpoint": endpoint]]]]]
    }

    private func tracks(_ rows: [JSON]) -> [Song] {
        PlaylistParser.parsePlaylistWithContinuation(Make.browsePage(sections: [Make.shelf(rows)]), playlistId: "MPREb_album").detail.tracks
    }

    @Test
    func musicVideoRowsExposeAudioRecordingFromCredits() {
        let tracks = self.tracks([Self.renderer("gQlMMD8auMs", credits: "MPTCqCDPprTDkJE"), Self.renderer("POe9SOEKotk", credits: "MPTC950BdJKBhGo")])
        #expect(tracks.map(\.videoId) == ["gQlMMD8auMs", "POe9SOEKotk"])
        #expect(tracks.map(\.audioTrackVideoId) == ["qCDPprTDkJE", "950BdJKBhGo"])
        #expect(tracks.allSatisfy { $0.musicVideoType == .omv })
    }

    @Test
    func audioRowsAndRowsWithoutCreditsHaveNoSeparateAudioId() {
        let tracks = self.tracks([
            Self.renderer("qCDPprTDkJE", credits: "MPTCqCDPprTDkJE", type: "MUSIC_VIDEO_TYPE_ATV"),
            Self.renderer("gQlMMD8auMs", credits: nil),
        ])
        #expect(tracks.map(\.audioTrackVideoId) == [nil, nil])
        #expect(tracks.first?.musicVideoType == .atv)
    }

    @Test
    func creditsMatchByPageTypeNotLabel() {
        let localized = Self.renderer("gQlMMD8auMs", credits: "MPTCqCDPprTDkJE", label: "Songwriter-Credits anzeigen")
        let artist: JSON = ["menu": Self.menu("Go to artist", browseId: "UCkbbMCA40i18i7UdjayMPAg", pageType: "MUSIC_PAGE_TYPE_ARTIST")]
        #expect(localized["musicResponsiveListItemRenderer"].trackCreditsVideoId == "qCDPprTDkJE")
        #expect(artist.trackCreditsVideoId == nil)
    }

    @Test
    func preferredAudioVideoIdSurvivesAlbumQueuePrep() {
        let tracks = self.tracks([Self.renderer("gQlMMD8auMs", credits: "MPTCqCDPprTDkJE")])
        let album = Album(id: "MPREb_album", title: "BORN PINK", artists: [Artist(id: "artist", name: "BLACKPINK")], thumbnailURL: nil, year: "2022", trackCount: 1)
        let queued = QueueSongMetadata.albumSongs(tracks, album: album, purpose: .playback(trackCount: 1))
        #expect(queued.map(\.preferredAudioVideoId) == ["qCDPprTDkJE"])
        #expect(Song(id: "a", title: "A", artists: [], videoId: "qCDPprTDkJE").preferredAudioVideoId == "qCDPprTDkJE")
    }
}
