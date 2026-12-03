import Foundation
import Testing
@testable import Kaset

@Suite("Native playback metadata", .serialized, .tags(.service))
@MainActor
struct NativePlaybackMetadataTests {
    private let playerService: PlayerService
    private let mockClient: MockYTMusicClient
    private let likeStatusManager: SongLikeStatusManager

    init() {
        self.mockClient = MockYTMusicClient()
        self.likeStatusManager = SongLikeStatusManager()
        self.likeStatusManager.setActiveAccountID(nil)
        self.playerService = PlayerService()
        self.playerService.setSongLikeStatusManager(self.likeStatusManager)
        self.playerService.setYTMusicClient(self.mockClient)
    }

    private static func completeSong(id: String, likeStatus: LikeStatus = .like) -> Song {
        Song(
            id: id,
            title: "Complete \(id)",
            artists: [Artist(id: "UC1", name: "Artist")],
            videoId: id,
            musicVideoType: .omv,
            likeStatus: likeStatus,
            isInLibrary: false,
            feedbackTokens: FeedbackTokens(add: "add", remove: "remove")
        )
    }

    @Test("Only songs without account metadata from the next endpoint need a follow-up fetch")
    func needsNativeMetadataPredicate() {
        let complete = Self.completeSong(id: "complete")
        #expect(!self.playerService.needsNativePlaybackMetadata(complete))

        var missingTokens = complete
        missingTokens.feedbackTokens = nil
        #expect(self.playerService.needsNativePlaybackMetadata(missingTokens))
        #expect(self.playerService.needsNativePlaybackMetadata(TestFixtures.makeSong(id: "radio")))
    }

    @Test("Video availability follows the current track's native metadata, not a stale value")
    func videoAvailabilityFollowsNativeMetadata() {
        self.playerService.currentTrackHasVideo = true
        self.playerService.currentTrack = TestFixtures.makeSong(id: "no-type")
        self.playerService.syncVideoAvailabilityWithCurrentTrack()
        #expect(!self.playerService.currentTrackHasVideo)

        var musicVideo = TestFixtures.makeSong(id: "omv")
        musicVideo.musicVideoType = .omv
        self.playerService.currentTrack = musicVideo
        self.playerService.syncVideoAvailabilityWithCurrentTrack()
        #expect(self.playerService.currentTrackHasVideo)

        var audioTrack = TestFixtures.makeSong(id: "atv")
        audioTrack.musicVideoType = .atv
        audioTrack.hasVideo = true
        self.playerService.currentTrack = audioTrack
        self.playerService.syncVideoAvailabilityWithCurrentTrack()
        #expect(!self.playerService.currentTrackHasVideo)

        self.playerService.currentTrack = nil
        self.playerService.syncVideoAvailabilityWithCurrentTrack()
        #expect(!self.playerService.currentTrackHasVideo)
    }

    @Test("A track the page advances to on its own gets like and video state from the API")
    func pageAdvancedTrackFetchesNativeMetadata() async {
        self.mockClient.songResponses["page-next"] = Self.completeSong(id: "page-next")
        self.playerService.currentTrack = TestFixtures.makeSong(id: "page-previous")
        self.playerService.currentTrackLikeStatus = .dislike

        self.playerService.updateTrackMetadata(
            title: "Autoplay Song",
            artist: "Autoplay Artist",
            thumbnailUrl: "",
            videoId: "page-next"
        )

        #expect(self.playerService.currentTrack?.videoId == "page-next")
        #expect(self.playerService.currentTrackLikeStatus == .indifferent)
        await self.playerService.observedTrackMetadataFetchTask?.value

        #expect(self.mockClient.getSongVideoIds == ["page-next"])
        #expect(self.playerService.currentTrackLikeStatus == .like)
        #expect(self.playerService.currentTrack?.musicVideoType == .omv)
        #expect(self.playerService.currentTrackHasVideo)
    }

    @Test("A native queue advance fetches metadata the queue entry lacks")
    func nativeQueueAdvanceFetchesMissingMetadata() async {
        var radioSong = TestFixtures.makeSong(id: "radio-next")
        radioSong.likeStatus = .like
        self.mockClient.songResponses["radio-next"] = Self.completeSong(id: "radio-next")
        self.playerService.setQueue([TestFixtures.makeSong(id: "radio-current"), radioSong])
        self.playerService.currentIndex = 0
        self.playerService.currentTrack = self.playerService.queue.first

        self.playerService.advanceQueueStateForNativeNavigation(to: 1)
        await self.playerService.observedTrackMetadataFetchTask?.value

        #expect(self.mockClient.getSongVideoIds == ["radio-next"])
        #expect(self.playerService.currentTrack?.videoId == "radio-next")
        #expect(self.playerService.currentTrackLikeStatus == .like)
        #expect(self.playerService.currentTrackHasVideo)
        #expect(self.playerService.queue[1].musicVideoType == .omv)
        #expect(self.playerService.queue[1].feedbackTokens != nil)
    }

    @Test("Replaying a fetched queue entry keeps its video availability without another request")
    func replayedQueueEntryKeepsFetchedVideoType() async {
        let radioSong = TestFixtures.makeSong(id: "radio-repeat")
        self.mockClient.songResponses["radio-repeat"] = Self.completeSong(id: "radio-repeat")
        self.playerService.setQueue([TestFixtures.makeSong(id: "radio-first"), radioSong])
        self.playerService.currentIndex = 0
        self.playerService.currentTrack = self.playerService.queue.first

        self.playerService.advanceQueueStateForNativeNavigation(to: 1)
        await self.playerService.observedTrackMetadataFetchTask?.value
        self.playerService.advanceQueueStateForNativeNavigation(to: 0)
        self.playerService.advanceQueueStateForNativeNavigation(to: 1)

        #expect(self.mockClient.getSongVideoIds == ["radio-repeat"])
        #expect(self.playerService.currentTrack?.musicVideoType == .omv)
        #expect(self.playerService.currentTrackHasVideo)
    }

    @Test("A native queue advance to a fully described entry makes no extra request")
    func nativeQueueAdvanceSkipsCompleteEntries() {
        let complete = Self.completeSong(id: "complete-next", likeStatus: .dislike)
        self.playerService.setQueue([TestFixtures.makeSong(id: "complete-current"), complete])
        self.playerService.currentIndex = 0
        self.playerService.currentTrack = self.playerService.queue.first

        self.playerService.advanceQueueStateForNativeNavigation(to: 1)

        #expect(self.playerService.observedTrackMetadataFetchTask == nil)
        #expect(self.mockClient.getSongVideoIds.isEmpty)
        #expect(self.playerService.currentTrackLikeStatus == .dislike)
        #expect(self.playerService.currentTrackHasVideo)
    }

    @Test("A superseded metadata follow-up never requests the track it was scheduled for")
    func supersededFollowUpIsCancelled() async {
        self.playerService.currentTrack = TestFixtures.makeSong(id: "first-page")
        self.playerService.updateTrackMetadata(title: "Second", artist: "A", thumbnailUrl: "", videoId: "second-page")
        let supersededTask = self.playerService.observedTrackMetadataFetchTask
        self.playerService.updateTrackMetadata(title: "Third", artist: "A", thumbnailUrl: "", videoId: "third-page")
        await supersededTask?.value
        await self.playerService.observedTrackMetadataFetchTask?.value

        #expect(self.playerService.currentTrack?.videoId == "third-page")
        #expect(self.mockClient.getSongVideoIds == ["third-page"])
    }
}
