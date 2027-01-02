import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct PlaylistPlaybackActionsTests {
    var mockClient: MockYTMusicClient

    init() {
        self.mockClient = MockYTMusicClient()
    }

    @Test("Playlist loading stops at a repeated or missing cursor and preserves duplicate songs", arguments: [
        "mock-playlist-continuation|VL-pages|0", "second", nil,
    ] as [String?])
    func playlistContinuationCompletion(lastToken: String?) async {
        let playlist = TestFixtures.makePlaylist(id: "VL-pages")
        let initial = TestFixtures.makeSong(id: "initial")
        let repeated = TestFixtures.makeSong(id: "repeat")
        self.mockClient.playlistDetails[playlist.id] = PlaylistDetail(playlist: playlist, tracks: [initial])
        self.mockClient.playlistContinuationTracks[playlist.id] = [[repeated]]
        self.mockClient.forcedPlaylistContinuationResponses = [
            PlaylistContinuationResponse(tracks: [repeated], continuationToken: "second"),
            PlaylistContinuationResponse(tracks: [repeated], continuationToken: lastToken),
        ]
        let player = PlayerService()

        await PlaylistPlaybackActions.playPlaylist(playlist, client: self.mockClient, playerService: player).value

        #expect(self.mockClient.getPlaylistContinuationTokens == ["mock-playlist-continuation|VL-pages|0", "second"])
        #expect(player.queue.map(\.videoId) == ["initial", "repeat", "repeat"])
        #expect(!player.queueLoader.isQueueLoading)
        #expect(player.queueLoader.canRetry == (lastToken != nil))
        guard lastToken != nil else { return }
        let additional = TestFixtures.makeSong(id: "additional")
        self.mockClient.forcedPlaylistContinuationResponses = [
            PlaylistContinuationResponse(tracks: [repeated], continuationToken: "recovered"),
            PlaylistContinuationResponse(tracks: [additional], continuationToken: nil),
        ]
        await player.queueLoader.retryLoading()
        #expect(self.mockClient.getPlaylistContinuationTokens.suffix(2) == ["second", "recovered"])
        #expect(player.queue.map(\.videoId) == ["initial", "repeat", "repeat", "additional"])
        #expect(!player.queueLoader.canRetry)
    }

    @Test("Radio playlist tracks use browse playability when queue endpoint disagrees")
    func radioPlaylistTracksUseBrowsePlayability() {
        let browseTrack = Song(
            id: "track-1",
            title: "Track 1",
            artists: [],
            thumbnailURL: URL(string: "https://example.com/browse.jpg"),
            videoId: "video-1",
            isPlayable: false,
            isExplicit: true,
            audioTrackVideoId: "audio-1"
        )
        let queueTrack = Song(
            id: "track-1",
            title: "Track 1",
            artists: [],
            thumbnailURL: URL(string: "https://example.com/queue.jpg"),
            videoId: "video-1",
            isPlayable: true,
            isExplicit: true
        )

        let tracks = PlaylistPlaybackActions.tracksForPlaylistPlayback(
            browseTracks: [browseTrack],
            queueTracks: [queueTrack]
        )

        #expect(tracks.count == 1)
        #expect(tracks.first?.isPlayable == false)
        #expect(tracks.first?.thumbnailURL == queueTrack.thumbnailURL)
        #expect(tracks.first?.isExplicit == true)
        #expect(tracks.first?.audioTrackVideoId == "audio-1")
    }

    @Test("Radio playlist tracks retain known audio IDs when playability agrees", arguments: [nil, "queue-audio"] as [String?])
    func radioPlaylistTracksRetainAudioIDs(queueAudioID: String?) {
        var browseTrack = TestFixtures.makeSong(id: "music-video")
        browseTrack.audioTrackVideoId = "browse-audio"
        let duplicateWithoutAudioID = TestFixtures.makeSong(id: browseTrack.videoId)
        var queueTrack = TestFixtures.makeSong(id: browseTrack.videoId, title: "Queue title")
        queueTrack.audioTrackVideoId = queueAudioID
        let queueOnlyTrack = TestFixtures.makeSong(id: "queue-only")

        let tracks = PlaylistPlaybackActions.tracksForPlaylistPlayback(
            browseTracks: [browseTrack, duplicateWithoutAudioID],
            queueTracks: [queueTrack, queueOnlyTrack]
        )

        #expect(tracks.map(\.videoId) == [queueTrack.videoId, queueOnlyTrack.videoId])
        #expect(tracks.first?.title == queueTrack.title)
        #expect(tracks.first?.audioTrackVideoId == queueAudioID ?? "browse-audio")
        #expect(tracks.last == queueOnlyTrack)
    }

    @Test("Playable playlist artwork filters unavailable songs and fills missing thumbnails")
    func playablePlaylistArtworkFiltersAndFillsThumbnails() {
        let playlist = TestFixtures.makePlaylist(id: "VL-playlist", title: "Playlist")
        let unavailable = Song(
            id: "unavailable",
            title: "Unavailable",
            artists: [],
            videoId: "unavailable",
            isPlayable: false
        )
        let playable = Song(
            id: "playable",
            title: "Playable",
            artists: [],
            thumbnailURL: nil,
            videoId: "playable",
            isPlayable: true,
            isExplicit: true,
            audioTrackVideoId: "audio-playable"
        )

        let songs = PlaylistPlaybackActions.playableSongsWithPlaylistArtwork(
            [unavailable, playable],
            playlist: playlist
        )

        #expect(songs.map(\.videoId) == ["playable"])
        #expect(songs.first?.thumbnailURL == playlist.thumbnailURL)
        #expect(songs.first?.isExplicit == true)
        #expect(songs.first?.audioTrackVideoId == "audio-playable")
    }

    @Test("Remaining playlist tracks tolerate removal from the initially queued prefix")
    func remainingTracksTolerateInitialRemoval() {
        let initial = [
            TestFixtures.makeSong(id: "a"),
            TestFixtures.makeSong(id: "b"),
        ]
        let full = [
            TestFixtures.makeSong(id: "b"),
            TestFixtures.makeSong(id: "c"),
            TestFixtures.makeSong(id: "d"),
        ]

        let remaining = PlaylistPlaybackActions.remainingTracks(after: initial, in: full)

        #expect(remaining.map(\.videoId) == ["c", "d"])
    }

    @Test("Remaining playlist tracks preserve authored duplicates")
    func remainingTracksPreserveDuplicates() {
        let initial = [TestFixtures.makeSong(id: "duplicate")]
        let full = [
            TestFixtures.makeSong(id: "duplicate"),
            TestFixtures.makeSong(id: "duplicate"),
            TestFixtures.makeSong(id: "tail"),
        ]

        let remaining = PlaylistPlaybackActions.remainingTracks(after: initial, in: full)

        #expect(remaining.map(\.videoId) == ["duplicate", "tail"])
    }

    @Test("Remaining playlist tracks distinguish duplicate occurrences")
    func remainingTracksUsePlaylistOccurrenceIdentity() {
        let initial = [
            Song(
                id: "duplicate",
                title: "Duplicate",
                artists: [],
                videoId: "duplicate",
                playlistSetVideoId: "set-1"
            ),
        ]
        let full = [
            Song(
                id: "duplicate",
                title: "Duplicate",
                artists: [],
                videoId: "duplicate",
                playlistSetVideoId: "set-2"
            ),
            TestFixtures.makeSong(id: "tail"),
        ]

        let remaining = PlaylistPlaybackActions.remainingTracks(after: initial, in: full)

        #expect(remaining.map(\.playlistSetVideoId) == ["set-2", nil])
        #expect(remaining.map(\.videoId) == ["duplicate", "tail"])
    }
}
