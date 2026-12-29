import AVFoundation
import Foundation
import Testing
@testable import Kaset

enum TestFixtures {
    static func audioStream(_ url: URL) -> NativeAudioStream {
        NativeAudioStream(url: url, bitrate: 128_000)
    }

    static func makeSilentAudio(seconds: Int = 3) throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "kaset-\(UUID().uuidString).wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100))
        buffer.frameLength = buffer.frameCapacity
        let samples = try #require(buffer.floatChannelData)
        samples[0].update(repeating: 0, count: Int(buffer.frameLength))
        for _ in 0 ..< seconds {
            try file.write(from: buffer)
        }
        return url
    }

    static func makeSong(
        id: String = "test-video-id",
        title: String = "Test Song",
        artistName: String = "Test Artist",
        artistId: String = "UC123",
        duration: TimeInterval? = 180
    ) -> Song {
        Song(
            id: id,
            title: title,
            artists: [Artist(id: artistId, name: artistName)],
            album: nil,
            duration: duration,
            thumbnailURL: URL(string: "https://example.com/thumb.jpg"),
            videoId: id
        )
    }

    static func makeSongs(count: Int) -> [Song] {
        (0 ..< count).map { index in
            self.makeSong(
                id: "video-\(index)",
                title: "Song \(index)",
                artistName: "Artist \(index)",
                artistId: "UC\(index)"
            )
        }
    }

    static func makeAlbum(
        id: String = "MPRE-test-album",
        title: String = "Test Album",
        artistName: String = "Test Artist",
        year: String? = "2024",
        libraryTargetId: String? = nil
    ) -> Album {
        Album(
            id: id,
            title: title,
            artists: artistName.isEmpty ? [] : [Artist(id: "UC123", name: artistName)],
            thumbnailURL: URL(string: "https://example.com/album.jpg"),
            year: year,
            trackCount: 12,
            libraryTargetId: libraryTargetId
        )
    }

    static func makeArtist(
        id: String = "UC123",
        name: String = "Test Artist",
        profileKind: ArtistProfileKind = .unknown
    ) -> Artist {
        Artist(
            id: id,
            name: name,
            thumbnailURL: URL(string: "https://example.com/artist.jpg"),
            profileKind: profileKind
        )
    }

    static func makePlaylist(
        id: String = "VL-test-playlist",
        title: String = "Test Playlist",
        author: Artist? = Artist.inline(name: "Test User", namespace: "playlist-author"),
        canDelete: Bool = false
    ) -> Playlist {
        Playlist(
            id: id,
            title: title,
            description: "A test playlist",
            thumbnailURL: URL(string: "https://example.com/playlist.jpg"),
            trackCount: 25,
            author: author,
            canDelete: canDelete
        )
    }

    static func makePlaylistDetail(
        playlist: Playlist? = nil,
        trackCount: Int = 10,
        libraryTargetId: String? = nil
    ) -> PlaylistDetail {
        let pl = playlist ?? self.makePlaylist()
        return PlaylistDetail(
            playlist: pl,
            tracks: self.makeSongs(count: trackCount),
            duration: "\(trackCount * 3) minutes",
            libraryTargetId: libraryTargetId
        )
    }

    static func makeArtistDetail(
        artist: Artist? = nil,
        songCount: Int = 5,
        albumCount: Int = 3,
        playlistCount: Int = 0,
        featuredOnPlaylistCount: Int = 0,
        similarArtistCount: Int = 0,
        monthlyAudience: String? = nil
    ) -> ArtistDetail {
        let a = artist ?? self.makeArtist()
        let playlists = (0 ..< playlistCount).map { index in
            self.makePlaylist(id: "VL-artist-\(index)", title: "Artist Playlist \(index)", author: Artist.inline(name: a.name, namespace: "playlist-author"))
        }
        let featuredOnSectionPlaylists = (0 ..< featuredOnPlaylistCount).map { index in
            self.makePlaylist(id: "VL-featured-\(index)", title: "Featured Playlist \(index)", author: Artist.inline(name: "Various Artists", namespace: "playlist-author"))
        }
        let albums = (0 ..< albumCount).map { index in
            self.makeAlbum(id: "MPRE-\(index)", title: "Album \(index)")
        }
        return ArtistDetail(
            artist: a,
            description: "A test artist description",
            songs: self.makeSongs(count: songCount),
            orderedSections: [
                albums.isEmpty ? nil : ArtistDetailSection(
                    title: "Albums",
                    content: .albums(albums)
                ),
                featuredOnSectionPlaylists.isEmpty ? nil : ArtistDetailSection(
                    title: "Featured on",
                    content: .playlists(featuredOnSectionPlaylists)
                ),
                playlists.isEmpty ? nil : ArtistDetailSection(
                    title: "Playlists",
                    content: .playlists(playlists)
                ),
                similarArtistCount > 0
                    ? ArtistDetailSection(
                        title: "Similar artists",
                        content: .artists((0 ..< similarArtistCount).map { index in
                            self.makeArtist(id: "UC-similar-\(index)", name: "Similar Artist \(index)")
                        })
                    )
                    : nil,
            ].compactMap(\.self),
            thumbnailURL: a.thumbnailURL,
            monthlyAudience: monthlyAudience
        )
    }

    static func makeHomeSection(
        id: String = UUID().uuidString,
        title: String = "Test Section",
        itemCount: Int = 5,
        isChart: Bool = false
    ) -> HomeSection {
        HomeSection(
            id: id,
            title: title,
            items: self.makeSongs(count: itemCount).map { .song($0) },
            isChart: isChart
        )
    }

    static func makeHomeResponse(sectionCount: Int = 3) -> HomeResponse {
        HomeResponse(
            sections: (0 ..< sectionCount).map { index in
                self.makeHomeSection(
                    id: "section-\(index)",
                    title: "Section \(index)"
                )
            }
        )
    }

    static func makeSearchResponse(
        songCount: Int = 5,
        albumCount: Int = 2,
        artistCount: Int = 2,
        playlistCount: Int = 2
    ) -> SearchResponse {
        let items: [SearchResultItem] =
            self.makeSongs(count: songCount).map(SearchResultItem.song)
                + (0 ..< albumCount).map { index in
                    SearchResultItem.album(self.makeAlbum(id: "MPRE-search-\(index)", title: "Search Album \(index)"))
                }
                + (0 ..< artistCount).map { index in
                    SearchResultItem.artist(self.makeArtist(id: "UC-search-\(index)", name: "Search Artist \(index)"))
                }
                + (0 ..< playlistCount).map { index in
                    SearchResultItem.playlist(self.makePlaylist(id: "VL-search-\(index)", title: "Search Playlist \(index)"))
                }
        return SearchResponse(items: items)
    }

    static func makePodcastShow(
        id: String = "MPSPPLXz2p9test123",
        title: String = "Test Podcast",
        author: String? = "Test Host"
    ) -> PodcastShow {
        PodcastShow(
            id: id,
            title: title,
            author: author,
            description: "A test podcast show",
            thumbnailURL: URL(string: "https://example.com/podcast.jpg"),
            episodeCount: 50
        )
    }

    static func makePodcastEpisode(
        id: String = "episode",
        showTitle: String? = nil,
        showBrowseId: String? = nil,
        publishedDate: String? = nil,
        duration: String? = nil,
        durationSeconds: Int? = nil
    ) -> PodcastEpisode {
        PodcastEpisode(
            id: id,
            title: "Episode",
            showTitle: showTitle,
            showBrowseId: showBrowseId,
            description: nil,
            thumbnailURL: nil,
            publishedDate: publishedDate,
            duration: duration,
            durationSeconds: durationSeconds,
            playbackProgress: 0,
            isPlayed: false
        )
    }

    static func json(_ name: String) throws -> JSON {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw URLError(.fileDoesNotExist)
        }
        return try JSON(data: Data(contentsOf: url))
    }
}
