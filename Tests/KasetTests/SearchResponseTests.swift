import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct SearchResponseTests {
    private struct Expectation {
        let item: SearchResultItem
        let id: String
        let title: String
        var subtitle: String?
        let type: String
        var videoId: String?
    }

    private static let url = URL(string: "https://example.com/thumb.jpg")
    private static let artists = [Artist(id: "a1", name: "Artist A"), Artist(id: "a2", name: "Artist B")]

    private static let episode = PodcastEpisode(
        id: "episode",
        title: "Episode",
        showTitle: "Show",
        showBrowseId: "MPSPPshow",
        description: nil,
        thumbnailURL: nil,
        publishedDate: "Jul 19, 2026",
        duration: nil,
        durationSeconds: nil,
        playbackProgress: 0,
        isPlayed: false
    )

    @Test("Each result kind exposes its id, title, subtitle, thumbnail, type, and playable video")
    func resultMetadata() {
        let song = Song(id: "s1", title: "Song", artists: Self.artists, thumbnailURL: Self.url, videoId: "s1")
        let album = Album(id: "al1", title: "Album", artists: Self.artists, thumbnailURL: Self.url, year: nil, trackCount: nil)
        var audiobook = album
        audiobook.kind = .audiobook
        let author = Artist.inline(name: "Playlist Author", namespace: "playlist-author")
        let cases = [
            Expectation(item: .song(song), id: "song-s1", title: "Song", subtitle: "Artist A, Artist B", type: "Song", videoId: "s1"),
            Expectation(item: .album(album), id: "album-al1", title: "Album", subtitle: "Artist A, Artist B", type: "Album"),
            Expectation(item: .album(audiobook), id: "album-al1", title: "Album", subtitle: "Artist A, Artist B", type: String(localized: "Audiobook")),
            Expectation(item: .artist(Artist(id: "ar1", name: "Artist", thumbnailURL: Self.url)), id: "artist-ar1", title: "Artist", type: "Artist"),
            Expectation(
                item: .playlist(Playlist(id: "p1", title: "Playlist", description: nil, thumbnailURL: Self.url, trackCount: nil, author: author)),
                id: "playlist-p1",
                title: "Playlist",
                subtitle: "Playlist Author",
                type: "Playlist"
            ),
        ]
        for expected in cases {
            #expect(expected.item.id == expected.id)
            #expect(expected.item.title == expected.title)
            #expect(expected.item.subtitle == expected.subtitle)
            #expect(expected.item.thumbnailURL == Self.url)
            #expect(expected.item.resultType == expected.type)
            #expect(expected.item.videoId == expected.videoId)
        }
    }

    @Test("Playlist browse aliases share one content identity")
    func playlistAliasesShareContentIdentity() {
        let browse = Playlist(id: "VLPLfixture", title: "Fixture", description: nil, thumbnailURL: nil, trackCount: nil)
        let raw = Playlist(id: "PLfixture", title: "Fixture", description: nil, thumbnailURL: nil, trackCount: nil)
        #expect(SearchResultItem.playlist(browse).contentIdentity == SearchResultItem.playlist(raw).contentIdentity)
    }

    @Test("Video, profile, and podcast episode results expose semantic metadata")
    func semanticResultMetadata() {
        let video = Song(id: "video", title: "Video", artists: Self.artists, videoId: "video", musicVideoType: .omv)
        let videoItem = SearchResultItem.video(video)
        #expect(videoItem.resultType == "Video" && videoItem.videoId == "video" && videoItem.songPayload == video)

        let profile = SearchResultItem.profile(Artist(id: "UCprofile", name: "Profile", profileKind: .profile))
        #expect(profile.resultType == "Profile" && profile.usesCircularThumbnail)

        let episode = SearchResultItem.podcastEpisode(Self.episode)
        #expect(episode.resultType == "Episode")
        #expect(episode.videoId == "episode")
        #expect(episode.songPayload == Self.episode.playbackSong)
        #expect(episode.subtitle == "Jul 19, 2026 • Show")
    }

    @Test("Responses preserve server ranking and project each kind")
    func orderedSearchResponsePreservesRanking() {
        #expect(SearchResponse.empty.isEmpty && SearchResponse.empty.allItems.isEmpty)
        let audiobook = Album(id: "MPREb_audiobook", title: "Audiobook", artists: [], thumbnailURL: nil, year: nil, trackCount: nil, kind: .audiobook)
        let items: [SearchResultItem] = [
            .profile(Artist(id: "UCprofile", name: "Profile", profileKind: .profile)),
            .video(Song(id: "video", title: "Video", artists: [], videoId: "video", musicVideoType: .ugc)),
            .podcastEpisode(Self.episode),
            .artist(Artist(id: "UCartist", name: "Artist", profileKind: .artist)),
            .song(Song(id: "song", title: "Song", artists: [], videoId: "song")),
            .album(audiobook),
        ]
        let response = SearchResponse(items: items, continuationToken: "next")
        #expect(!response.isEmpty)
        #expect(response.allItems.map(\.id) == items.map(\.id))
        #expect(response.songs.map(\.id) == ["song"])
        #expect(response.videos.map(\.id) == ["video"])
        #expect(response.artists.map(\.id) == ["UCartist"])
        #expect(response.profiles.map(\.id) == ["UCprofile"])
        #expect(response.podcastEpisodes.map(\.id) == ["episode"])
        #expect(response.albums.map(\.kind) == [.audiobook])
        #expect(response.continuationToken == "next")
    }
}
