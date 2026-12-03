import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct ScriptCommandsTests {
    init() {
        PlayerService.shared = nil
    }

    func waitUntil(
        timeout: Duration = .seconds(1),
        pollInterval: Duration = .milliseconds(10),
        _ condition: () -> Bool
    ) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)

        while !condition() {
            guard clock.now < deadline else { return condition() }
            try? await Task.sleep(for: pollInterval)
        }

        return true
    }

    @Test("GetPlayerInfo returns error JSON when PlayerService is nil")
    func getPlayerInfoReturnsErrorWhenNil() {
        PlayerService.shared = nil

        let command = GetPlayerInfoCommand()
        let result = command.performDefaultImplementation() as? String

        #expect(result?.contains("error") == true)
        #expect(result?.contains("Player not available") == true)
    }

    @Test("GetPlayerInfo returns valid JSON with player state")
    func getPlayerInfoReturnsValidJSON() {
        let playerService = PlayerService()
        PlayerService.shared = playerService

        let command = GetPlayerInfoCommand()
        let result = command.performDefaultImplementation() as? String

        #expect(result != nil)

        if let jsonData = result?.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        {
            #expect(json["isPlaying"] != nil)
            #expect(json["isPaused"] != nil)
            #expect(json["volume"] != nil)
            #expect(json["shuffling"] != nil)
            #expect(json["repeating"] != nil)
            #expect(json["muted"] != nil)
            #expect(json["likeStatus"] != nil)
        } else {
            Issue.record("Failed to parse JSON response")
        }

        PlayerService.shared = nil
    }

    @Test("GetPlayerInfo includes track info when track is playing")
    func getPlayerInfoIncludesTrackInfo() {
        let playerService = PlayerService()
        playerService.currentTrack = Song(
            id: "test-id",
            title: "Test Song",
            artists: [Artist(id: "artist-1", name: "Test Artist")],
            album: Album(id: "album-1", title: "Test Album", artists: nil, thumbnailURL: nil, year: nil, trackCount: nil),
            duration: 180,
            thumbnailURL: URL(string: "https://example.com/thumb.jpg"),
            videoId: "test-video-id"
        )
        PlayerService.shared = playerService

        let command = GetPlayerInfoCommand()
        let result = command.performDefaultImplementation() as? String

        #expect(result != nil)

        if let jsonData = result?.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
           let trackInfo = json["currentTrack"] as? [String: Any]
        {
            #expect(trackInfo["name"] as? String == "Test Song")
            #expect(trackInfo["artist"] as? String == "Test Artist")
            #expect(trackInfo["album"] as? String == "Test Album")
            #expect(trackInfo["videoId"] as? String == "test-video-id")
            #expect(trackInfo["duration"] as? TimeInterval == 180)
        } else {
            Issue.record("Failed to parse track info from JSON response")
        }

        PlayerService.shared = nil
    }

    @Test("GetPlayerInfo reports music ad state")
    func getPlayerInfoReportsMusicAdState() {
        let playerService = PlayerService()
        PlayerService.shared = playerService
        YouTubePlayerService.shared = nil

        #expect(self.playerInfo()?["isAd"] as? Bool == false)
        #expect(self.playerInfo()?["video"] == nil)

        playerService.isShowingAd = true
        #expect(self.playerInfo()?["isAd"] as? Bool == true)

        PlayerService.shared = nil
    }

    @Test("GetPlayerInfo reports YouTube video playback and ad state")
    func getPlayerInfoReportsVideoAdState() {
        PlayerService.shared = PlayerService()
        let youtubePlayerService = YouTubePlayerService(
            playbackController: MockYouTubeWatchPlaybackController(),
            shouldPopOutOnNavigateAway: { false }
        )
        YouTubePlayerService.shared = youtubePlayerService
        youtubePlayerService.play(video: MockYouTubeClient.makeVideo(videoId: "content", title: "Content"))
        youtubePlayerService.updatePlaybackState(.init(
            isPlaying: true, progress: 2, duration: 15,
            videoId: "content", title: nil, isAd: true
        ))

        let video = self.playerInfo()?["video"] as? [String: Any]
        #expect(video?["isAd"] as? Bool == true)
        #expect(video?["isPlaying"] as? Bool == true)
        #expect(video?["videoId"] as? String == "content")
        #expect(video?["title"] as? String == "Content")
        #expect(self.playerInfo()?["isAd"] as? Bool == false)

        youtubePlayerService.updatePlaybackState(.init(
            isPlaying: true, progress: 3, duration: 60,
            videoId: "content", title: "Content", isAd: false
        ))
        #expect((self.playerInfo()?["video"] as? [String: Any])?["isAd"] as? Bool == false)

        YouTubePlayerService.shared = nil
        PlayerService.shared = nil
    }

    @Test("GetPlayerInfo reports only the video when Music is disabled")
    func getPlayerInfoReportsVideoInVideoOnlyMode() {
        let settings = SettingsManager.shared
        let originalExperience = settings.appExperience
        let originalSource = settings.appSource
        PlayerService.shared = PlayerService()
        let youtubePlayerService = YouTubePlayerService(
            playbackController: MockYouTubeWatchPlaybackController(),
            shouldPopOutOnNavigateAway: { false }
        )
        YouTubePlayerService.shared = youtubePlayerService
        defer {
            YouTubePlayerService.shared = nil
            PlayerService.shared = nil
            settings.appExperience = originalExperience
            settings.appSource = originalSource
        }

        settings.appExperience = .videoOnly
        let idleCommand = GetPlayerInfoCommand()
        let idleResult = idleCommand.performDefaultImplementation() as? String
        #expect(idleResult?.contains("Player not available") == true)
        #expect(idleCommand.scriptErrorString?.contains("App Mode") == true)

        youtubePlayerService.play(video: MockYouTubeClient.makeVideo(videoId: "content", title: "Content"))
        youtubePlayerService.updatePlaybackState(.init(
            isPlaying: true, progress: 2, duration: 15,
            videoId: "content", title: nil, isAd: true
        ))

        let command = GetPlayerInfoCommand()
        let result = command.performDefaultImplementation() as? String
        let info = result?.data(using: .utf8).flatMap {
            try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
        }
        let video = info?["video"] as? [String: Any]
        #expect(command.scriptErrorNumber == 0)
        #expect(info.map { Array($0.keys) } == ["video"])
        #expect(video?["videoId"] as? String == "content")
        #expect(video?["title"] as? String == "Content")
        #expect(video?["isAd"] as? Bool == true)
        #expect(video?["isPlaying"] as? Bool == true)
    }

    private func playerInfo() -> [String: Any]? {
        let result = GetPlayerInfoCommand().performDefaultImplementation() as? String
        guard let data = result?.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    @Test("GetPlayerInfo returns correct repeat mode values")
    func getPlayerInfoReturnsCorrectRepeatMode() {
        let playerService = PlayerService()
        PlayerService.shared = playerService

        let repeatModes: [(action: () -> Void, expected: String)] = [
            ({}, "off"),
            ({ playerService.cycleRepeatMode() }, "all"),
            ({ playerService.cycleRepeatMode() }, "one"),
            ({ playerService.cycleRepeatMode() }, "off"),
        ]

        for (action, expected) in repeatModes {
            action()
            let command = GetPlayerInfoCommand()
            let result = command.performDefaultImplementation() as? String

            if let jsonData = result?.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
            {
                #expect(json["repeating"] as? String == expected, "Expected repeat mode '\(expected)'")
            }
        }

        PlayerService.shared = nil
    }

    @Test("ToggleShuffle toggles shuffle state when PlayerService exists")
    func toggleShuffleTogglesState() {
        let playerService = PlayerService()
        PlayerService.shared = playerService

        #expect(playerService.shuffleEnabled == false)

        let command = ToggleShuffleCommand()
        _ = command.performDefaultImplementation()

        #expect(playerService.shuffleEnabled == true)

        _ = command.performDefaultImplementation()

        #expect(playerService.shuffleEnabled == false)

        PlayerService.shared = nil
    }

    @Test("ToggleShuffle sets error when PlayerService is nil")
    func toggleShuffleSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = ToggleShuffleCommand()
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
        #expect(command.scriptErrorString?.contains("Player service not initialized") == true)
    }

    @Test("CycleRepeat cycles through repeat modes when PlayerService exists")
    func cycleRepeatCyclesThroughModes() {
        let playerService = PlayerService()
        PlayerService.shared = playerService

        #expect(playerService.repeatMode == .off)

        let command = CycleRepeatCommand()

        _ = command.performDefaultImplementation()
        #expect(playerService.repeatMode == .all)

        _ = command.performDefaultImplementation()
        #expect(playerService.repeatMode == .one)

        _ = command.performDefaultImplementation()
        #expect(playerService.repeatMode == .off)

        PlayerService.shared = nil
    }

    @Test("CycleRepeat sets error when PlayerService is nil")
    func cycleRepeatSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = CycleRepeatCommand()
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
        #expect(command.scriptErrorString?.contains("Player service not initialized") == true)
    }

    @Test("SetVolume sets error when PlayerService is nil")
    func setVolumeSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = SetVolumeCommand()
        command.directParameter = 50 as NSNumber
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
    }

    @Test("SetVolume sets error for invalid parameter type")
    func setVolumeSetsErrorForInvalidParameter() {
        let playerService = PlayerService()
        PlayerService.shared = playerService

        let command = SetVolumeCommand()
        command.directParameter = "not a number" as NSString
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == errAECoercionFail)
        #expect(command.scriptErrorString?.contains("Volume must be an integer") == true)

        PlayerService.shared = nil
    }

    @Test("Play sets error when PlayerService is nil")
    func playSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = PlayCommand()
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
        #expect(command.scriptErrorString?.contains("Player service not initialized") == true)
    }

    @Test("PlayVideo stays hidden while keeping the first-session gate closed until playback is confirmed")
    func playVideoKeepsFirstSessionGateClosedUntilPlaybackIsConfirmed() async {
        let playerService = PlayerService()
        let mockClient = MockYTMusicClient()
        playerService.setYTMusicClient(mockClient)
        PlayerService.shared = playerService

        let firstCommand = PlayVideoCommand()
        firstCommand.directParameter = "first-video-id" as NSString

        _ = firstCommand.performDefaultImplementation()
        let firstPlayLoaded = await self.waitUntil {
            playerService.pendingPlayVideoId == "first-video-id" &&
                playerService.currentTrack?.videoId == "first-video-id" &&
                playerService.queue.count == 1 &&
                playerService.queue.first?.videoId == "first-video-id" &&
                playerService.showMiniPlayer == false &&
                mockClient.getRadioQueueVideoIds == ["first-video-id"]
        }

        #expect(firstPlayLoaded)
        #expect(playerService.pendingPlayVideoId == "first-video-id")
        #expect(playerService.currentTrack?.videoId == "first-video-id")
        #expect(playerService.queue.count == 1)
        #expect(playerService.queue.first?.videoId == "first-video-id")
        #expect(playerService.showMiniPlayer == false)

        playerService.miniPlayerDismissed()
        #expect(playerService.showMiniPlayer == false)

        let secondCommand = PlayVideoCommand()
        secondCommand.directParameter = "second-video-id" as NSString

        _ = secondCommand.performDefaultImplementation()
        let secondPlayLoaded = await self.waitUntil {
            playerService.pendingPlayVideoId == "second-video-id" &&
                playerService.currentTrack?.videoId == "second-video-id" &&
                playerService.queue.count == 1 &&
                playerService.queue.first?.videoId == "second-video-id" &&
                playerService.showMiniPlayer == false &&
                mockClient.getRadioQueueVideoIds == ["first-video-id", "second-video-id"]
        }

        #expect(secondPlayLoaded)
        #expect(playerService.pendingPlayVideoId == "second-video-id")
        #expect(playerService.currentTrack?.videoId == "second-video-id")
        #expect(playerService.queue.count == 1)
        #expect(playerService.queue.first?.videoId == "second-video-id")
        #expect(playerService.showMiniPlayer == false)

        playerService.confirmPlaybackStarted()
        #expect(playerService.showMiniPlayer == false)

        let thirdCommand = PlayVideoCommand()
        thirdCommand.directParameter = "third-video-id" as NSString

        _ = thirdCommand.performDefaultImplementation()
        let thirdPlayLoaded = await self.waitUntil {
            playerService.pendingPlayVideoId == "third-video-id" &&
                playerService.currentTrack?.videoId == "third-video-id" &&
                playerService.queue.count == 1 &&
                playerService.queue.first?.videoId == "third-video-id" &&
                playerService.showMiniPlayer == false &&
                mockClient.getRadioQueueVideoIds == ["first-video-id", "second-video-id", "third-video-id"]
        }

        #expect(thirdPlayLoaded)
        #expect(playerService.pendingPlayVideoId == "third-video-id")
        #expect(playerService.currentTrack?.videoId == "third-video-id")
        #expect(playerService.queue.count == 1)
        #expect(playerService.queue.first?.videoId == "third-video-id")
        #expect(playerService.showMiniPlayer == false)
        #expect(mockClient.getRadioQueueCalled == true)
        #expect(mockClient.getRadioQueueVideoIds == ["first-video-id", "second-video-id", "third-video-id"])

        PlayerService.shared = nil
    }

    @Test("Pause sets error when PlayerService is nil")
    func pauseSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = PauseCommand()
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
    }

    @Test("PlayPause sets error when PlayerService is nil")
    func playPauseSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = PlayPauseCommand()
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
    }

    @Test("NextTrack sets error when PlayerService is nil")
    func nextTrackSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = NextTrackCommand()
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
    }

    @Test("PreviousTrack sets error when PlayerService is nil")
    func previousTrackSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = PreviousTrackCommand()
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
    }

    @Test("ToggleMute sets error when PlayerService is nil")
    func toggleMuteSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = ToggleMuteCommand()
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
    }

    @Test("LikeTrack sets error when PlayerService is nil")
    func likeTrackSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = LikeTrackCommand()
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
    }

    @Test("DislikeTrack sets error when PlayerService is nil")
    func dislikeTrackSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = DislikeTrackCommand()
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
    }

    @Test("GetPlayQueue returns error JSON when PlayerService is nil")
    func getPlayQueueReturnsErrorWhenNil() {
        PlayerService.shared = nil

        let command = GetPlayQueueCommand()
        let result = command.performDefaultImplementation() as? String

        #expect(result?.contains("error") == true)
        #expect(result?.contains("Player not available") == true)
    }

    @Test("GetPlayQueue returns valid JSON with empty queue")
    func getPlayQueueReturnsValidJSONWithEmptyQueue() {
        let playerService = PlayerService()
        PlayerService.shared = playerService

        let command = GetPlayQueueCommand()
        let result = command.performDefaultImplementation() as? String

        #expect(result != nil)

        if let jsonData = result?.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        {
            #expect(json["currentIndex"] as? Int == 0)
            #expect((json["tracks"] as? [[String: Any]])?.isEmpty == true)
        } else {
            Issue.record("Failed to parse JSON response")
        }

        PlayerService.shared = nil
    }

    @Test("GetPlayQueue returns valid JSON with tracks in queue")
    func getPlayQueueReturnsTracksInQueue() async {
        let playerService = PlayerService()
        await playerService.playQueue([
            Song(
                id: "song-1",
                title: "Song 1",
                artists: [Artist(id: "art-1", name: "Artist 1")],
                album: Album(id: "alb-1", title: "Album 1", artists: nil, thumbnailURL: nil, year: nil, trackCount: nil),
                duration: 120,
                thumbnailURL: URL(string: "https://example.com/song1.jpg"),
                videoId: "vid-1"
            ),
            Song(
                id: "song-2",
                title: "Song 2",
                artists: [Artist(id: "art-2", name: "Artist 2")],
                album: nil,
                duration: 180,
                thumbnailURL: nil,
                videoId: "vid-2"
            ),
        ], startingAt: 1)
        PlayerService.shared = playerService

        let command = GetPlayQueueCommand()
        let result = command.performDefaultImplementation() as? String

        #expect(result != nil)

        if let jsonData = result?.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        {
            #expect(json["currentIndex"] as? Int == 2)
            guard let tracks = json["tracks"] as? [[String: Any]] else {
                Issue.record("Missing tracks array")
                return
            }

            #expect(tracks.count == 2)
            #expect(tracks[0]["name"] as? String == "Song 1")
            #expect(tracks[0]["artist"] as? String == "Artist 1")
            #expect(tracks[0]["album"] as? String == "Album 1")
            #expect(tracks[0]["duration"] as? Double == 120)
            #expect(tracks[0]["videoId"] as? String == "vid-1")
            #expect(tracks[0]["audioVideoId"] as? String == "vid-1")
            #expect(tracks[0]["artworkURL"] as? String == "https://example.com/song1.jpg")

            #expect(tracks[1]["name"] as? String == "Song 2")
            #expect(tracks[1]["artist"] as? String == "Artist 2")
            #expect((tracks[1]["album"] as? String)?.isEmpty == true)
            #expect(tracks[1]["duration"] as? Double == 180)
            #expect(tracks[1]["videoId"] as? String == "vid-2")
            #expect(tracks[1]["audioVideoId"] as? String == "vid-2")
            #expect((tracks[1]["artworkURL"] as? String)?.isEmpty == true)
        } else {
            Issue.record("Failed to parse JSON response")
        }

        PlayerService.shared = nil
    }

    @Test("GetPlayQueue reports no active queue row for detached playback")
    func getPlayQueueReportsDetachedPlayback() async {
        let playerService = PlayerService()
        await playerService.playQueue([
            TestFixtures.makeSong(id: "queued-a"),
            TestFixtures.makeSong(id: "queued-b"),
        ], startingAt: 1)
        await playerService.play(song: TestFixtures.makeSong(id: "detached"))
        PlayerService.shared = playerService
        defer { PlayerService.shared = nil }

        let result = GetPlayQueueCommand().performDefaultImplementation() as? String
        let json = result?.data(using: .utf8).flatMap {
            try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
        }

        #expect(json?["currentIndex"] as? Int == 0)
        #expect((json?["tracks"] as? [[String: Any]])?.count == 2)
    }

    @Test("GetPlayQueue emits the audio recording ID through album playback paths", arguments: [false, true])
    func getPlayQueueEmitsPreferredAudioVideoId(usesDetailView: Bool) async {
        let album = Album(
            id: "MPREb_J7wVS5GlYZK",
            title: "BORN PINK",
            artists: [Artist(id: "artist", name: "BLACKPINK")],
            thumbnailURL: nil,
            year: "2022",
            trackCount: 1
        )
        let musicVideoRow = Song(
            id: "gQlMMD8auMs",
            title: "Pink Venom",
            artists: [Artist(id: "artist", name: "BLACKPINK")],
            videoId: "gQlMMD8auMs",
            musicVideoType: .omv,
            audioTrackVideoId: "qCDPprTDkJE"
        )
        let queued: [Song]
        if usesDetailView {
            guard #available(macOS 26.0, *) else { return }
            let playlist = TestFixtures.makePlaylist(id: album.id, title: album.title)
            let viewModel = PlaylistDetailViewModel(playlist: playlist, client: MockYTMusicClient())
            let view = PlaylistDetailView(playlist: playlist, viewModel: viewModel)
            queued = view.playableTracks([musicVideoRow], fallbackArtist: nil, fallbackAlbum: album)
        } else {
            queued = QueueSongMetadata.albumSongs(
                [musicVideoRow],
                album: album,
                purpose: .playback(trackCount: 1)
            )
        }
        let playerService = PlayerService()
        await playerService.playQueue(queued, startingAt: 0)
        PlayerService.shared = playerService
        defer { PlayerService.shared = nil }

        let result = GetPlayQueueCommand().performDefaultImplementation() as? String
        let json = result?.data(using: .utf8).flatMap {
            try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
        }
        let tracks = json?["tracks"] as? [[String: Any]]

        #expect(tracks?.count == 1)
        #expect(tracks?.first?["videoId"] as? String == "gQlMMD8auMs")
        #expect(tracks?.first?["audioVideoId"] as? String == "qCDPprTDkJE")
        #expect(playerService.queue.first?.musicVideoType == .omv)
    }

    @Test("PlayTrackAtIndex sets error when PlayerService is nil")
    func playTrackAtIndexSetsErrorWhenNil() {
        PlayerService.shared = nil

        let command = PlayTrackAtIndexCommand()
        command.directParameter = 1 as NSNumber
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == -1728)
        #expect(command.scriptErrorString?.contains("Player service not initialized") == true)
    }

    @Test("PlayTrackAtIndex sets error for invalid parameter type")
    func playTrackAtIndexSetsErrorForInvalidParameter() {
        let playerService = PlayerService()
        PlayerService.shared = playerService

        let command = PlayTrackAtIndexCommand()
        command.directParameter = "first" as NSString
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == errAECoercionFail)
        #expect(command.scriptErrorString?.contains("Track index must be an integer") == true)

        PlayerService.shared = nil
    }

    @Test("PlayTrackAtIndex sets error for out of bounds index")
    func playTrackAtIndexSetsErrorForOutOfBounds() async {
        let playerService = PlayerService()
        await playerService.playQueue([
            Song(id: "s1", title: "Song 1", artists: [], videoId: "v1"),
        ], startingAt: 0)
        PlayerService.shared = playerService

        let invalidIndices = [0, -1, 2, 5]
        for index in invalidIndices {
            let command = PlayTrackAtIndexCommand()
            command.directParameter = index as NSNumber
            _ = command.performDefaultImplementation()

            #expect(command.scriptErrorNumber == -1728)
            #expect(command.scriptErrorString?.contains("Index out of bounds") == true)
        }

        PlayerService.shared = nil
    }

    @Test("PlayTrackAtIndex executes successfully when within bounds")
    func playTrackAtIndexSucceedsWithinBounds() async {
        let playerService = PlayerService()
        await playerService.playQueue([
            Song(id: "s1", title: "Song 1", artists: [], videoId: "v1"),
            Song(id: "s2", title: "Song 2", artists: [], videoId: "v2"),
        ], startingAt: 0)
        PlayerService.shared = playerService

        let command = PlayTrackAtIndexCommand()
        command.directParameter = 2 as NSNumber
        _ = command.performDefaultImplementation()

        #expect(command.scriptErrorNumber == 0)

        PlayerService.shared = nil
    }
}
