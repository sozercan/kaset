import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
final class ScriptCommandsTests {
    static let invalidVideoIDs: [NSObject?] = [
        nil, [] as NSArray, "" as NSString, "  " as NSString, "https://music.youtube.com/watch?v=dQw4w9WgXcQ" as NSString,
        ["v1", ""] as NSArray, ["v1", 2] as NSArray, ["v1", "https://youtu.be/dQw4w9WgXcQ"] as NSArray, 5 as NSNumber,
    ]

    init() {
        PlayerService.shared = nil
    }

    isolated deinit {
        PlayerService.shared = nil
    }

    @Test("Every command reports a missing player, and info commands return error JSON", arguments: ScriptAction.allCases)
    func missingPlayer(action: ScriptAction) throws {
        let command = try Self.command(action)
        let result = self.run(command, [.setVolume, .playTrackAtIndex].contains(action) ? 1 as NSNumber : "v1" as NSString)
        #expect(command.scriptErrorNumber == -1728)
        if let result {
            #expect(result.contains("Player not available"))
        } else {
            #expect(command.scriptErrorString?.contains("Player service not initialized") == true)
        }
    }

    @Test("Play reports App Mode when Music is disabled")
    func musicDisabled() async {
        let settings = SettingsManager.shared
        let original = (settings.appExperience, settings.appSource)
        defer { (settings.appExperience, settings.appSource) = original }
        _ = await self.player()
        settings.appExperience = .videoOnly
        let command = PlayCommand()
        self.run(command)
        #expect(command.scriptErrorNumber == -1728 && command.scriptErrorString?.contains("App Mode") == true)
    }

    @Test("Player info reports state, the current track, and each repeat mode")
    func playerInfo() async throws {
        let player = await self.player()
        player.currentTrack = Song(
            id: "test-id", title: "Test Song", artists: [Artist(id: "MPLAUCtest123", name: "Test Artist")],
            album: Album(id: "OLAK5uy_test-123", title: "Test Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil),
            duration: 180, thumbnailURL: nil, videoId: "test-video-id"
        )
        let info = try self.json(GetPlayerInfoCommand())
        #expect(["isPlaying", "isPaused", "volume", "shuffling", "repeating", "muted", "likeStatus"].allSatisfy { info[$0].exists })
        #expect(info["currentTrack", "name"].string == "Test Song" && info["currentTrack", "artist"].string == "Test Artist" && info["currentTrack", "artistId"].string == "UCtest123")
        #expect(info["currentTrack", "album"].string == "Test Album" && info["currentTrack", "albumId"].string == "OLAK5uy_test-123" && info["currentTrack", "videoId"].string == "test-video-id")
        #expect(info["currentTrack", "duration"].double == 180)
        var modes: [String?] = []
        for _ in 0 ..< 4 {
            try modes.append(self.json(GetPlayerInfoCommand())["repeating"].string)
            self.run(CycleRepeatCommand())
        }
        #expect(modes == ["off", "all", "one", "off"])
        self.run(ToggleShuffleCommand())
        #expect(player.shuffleEnabled)
    }

    @Test("Number parameters must be integers", arguments: [ScriptAction.setVolume, .playTrackAtIndex])
    func invalidNumbers(action: ScriptAction) async throws {
        _ = await self.player()
        let command = try Self.command(action)
        self.run(command, "first" as NSString)
        #expect(command.scriptErrorNumber == errAECoercionFail && command.scriptErrorString?.contains("must be an integer") == true)
    }

    @Test("Play track at index accepts 1-based indexes within the queue", arguments: [(0, false), (-1, false), (2, true), (3, false)])
    func playTrackAtIndex(index: Int, valid: Bool) async {
        _ = await self.player(["v1", "v2"])
        let command = PlayTrackAtIndexCommand()
        self.run(command, index as NSNumber)
        #expect(command.scriptErrorNumber == (valid ? 0 : -1728))
        #expect(valid || command.scriptErrorString?.contains("Index out of bounds") == true)
    }

    @Test("Play queue lists tracks with the 1-based current index and audio recording IDs")
    func playQueue() async throws {
        let player = await self.player()
        #expect(try self.json(GetPlayQueueCommand())["tracks"].array.isEmpty)
        await player.playQueue([
            Song(id: "song-1", title: "Song 1", artists: [Artist(id: "art-1", name: "Artist 1")],
                 album: Album(id: "alb-1", title: "Album 1", artists: [], thumbnailURL: nil, year: nil, trackCount: nil),
                 duration: 120, thumbnailURL: URL(string: "https://example.com/song1.jpg"), videoId: "vid-1"),
            Song(id: "mv", title: "Song 2", artists: [], videoId: "mv", audioTrackVideoId: "atv"),
        ], startingAt: 1)
        let queue = try self.json(GetPlayQueueCommand())
        #expect(queue["currentIndex"].int == 2)
        #expect(queue["tracks"].array.map { $0["name"].string } == ["Song 1", "Song 2"])
        #expect(queue["tracks"][0]["artist"].string == "Artist 1" && queue["tracks"][0]["album"].string == "Album 1")
        #expect(queue["tracks"][0]["duration"].double == 120 && queue["tracks"][0]["artworkURL"].string == "https://example.com/song1.jpg")
        #expect(queue["tracks"][1]["album"].string?.isEmpty == true && queue["tracks"][1]["artworkURL"].string?.isEmpty == true)
        #expect(queue["tracks"].array.map { [$0["audioVideoId"].string, $0["artistId"].string, $0["albumId"].string] } == [["vid-1", "", ""], ["atv", "", ""]])

        await player.play(song: TestFixtures.makeSong(id: "detached"))
        #expect(try self.json(GetPlayQueueCommand())["currentIndex"].int == 0)
    }

    @Test("Album playback paths report the audio recording ID", arguments: [false, true])
    func albumAudioVideoID(usesDetailView: Bool) async throws {
        let album = Album(id: "MPREb_J7wVS5GlYZK", title: "BORN PINK", artists: [Artist(id: "artist", name: "BLACKPINK")], thumbnailURL: nil, year: "2022", trackCount: 1)
        let row = Song(id: "gQlMMD8auMs", title: "Pink Venom", artists: [], videoId: "gQlMMD8auMs", musicVideoType: .omv, audioTrackVideoId: "qCDPprTDkJE")
        var queued = QueueSongMetadata.albumSongs([row], album: album, purpose: .playback(trackCount: 1))
        if usesDetailView {
            guard #available(macOS 26.0, *) else { return }
            let playlist = TestFixtures.makePlaylist(id: album.id, title: album.title)
            let view = PlaylistDetailView(playlist: playlist, viewModel: PlaylistDetailViewModel(playlist: playlist, client: MockYTMusicClient()))
            queued = view.playableTracks([row], fallbackArtist: nil, fallbackAlbum: album)
        }
        let player = await self.player()
        await player.playQueue(queued, startingAt: 0)
        let track = try self.json(GetPlayQueueCommand())["tracks"][0]
        #expect(track["videoId"].string == "gQlMMD8auMs" && track["audioVideoId"].string == "qCDPprTDkJE")
        #expect(player.queue.first?.musicVideoType == .omv)
    }

    @Test("Play video stays hidden and keeps the first-session gate closed until playback is confirmed")
    func playVideoKeepsMiniPlayerHidden() async {
        let player = await self.player()
        let client = MockYTMusicClient()
        player.setYTMusicClient(client)
        for (index, id) in ["first", "second", "third"].enumerated() {
            self.run(PlayVideoCommand(), id as NSString)
            #expect(await self.waitUntil { player.currentTrack?.videoId == id && client.getRadioQueueVideoIds.count == index + 1 })
            #expect(player.pendingPlayVideoId == id && player.queue.map(\.videoId) == [id] && !player.isMiniPlayerVisible)
        }
        #expect(client.getRadioQueueVideoIds == ["first", "second", "third"])
    }

    @Test("Queue commands reject missing, empty, URL, or non-string video IDs", arguments: 0 ..< 9)
    func invalidVideoIDs(index: Int) async {
        let player = await self.player()
        let parameter = Self.invalidVideoIDs[index]
        for (command, message) in [(PlayVideosCommand(), "non-empty list"), (AddToQueueCommand(), "non-empty list"), (RemoveFromQueueCommand(), "non-empty string")] as [(KasetScriptCommand, String)] {
            guard !(command is RemoveFromQueueCommand) || !(parameter is NSArray) else { continue }
            self.run(command, parameter)
            #expect(command.scriptErrorNumber == errAECoercionFail && command.scriptErrorString?.contains(message) == true)
        }
        #expect(player.queue.isEmpty)
    }

    @Test("Play videos validates its starting index", arguments: ["second", "0", "-1", "3"])
    func playVideosStartingIndex(index: String) async {
        let player = await self.player()
        let command = PlayVideosCommand()
        self.run(command, ["v1", "v2"] as NSArray, ["startingAt": Int(index).map { $0 as NSNumber } ?? index as NSString])
        #expect(command.scriptErrorNumber == (Int(index) == nil ? Int(errAECoercionFail) : -1728) && player.queue.isEmpty)
    }

    @Test("Play videos replaces the queue with trimmed placeholders and starts at the given index")
    func playVideosReplacesQueue() async {
        let player = await self.player(["old"])
        self.run(PlayVideosCommand(), [" v1", "v2", "v3\n"] as NSArray, ["startingAt": 2 as NSNumber])
        #expect(await self.waitUntil { player.queue.map(\.videoId) == ["v1", "v2", "v3"] && player.currentTrack?.videoId == "v2" })
        #expect(player.currentIndex == 1 && player.queue.allSatisfy { $0.id == $0.videoId && $0.title == "Loading..." })

        self.run(PlayVideosCommand(), "solo" as NSString)
        #expect(await self.waitUntil { player.queue.map(\.videoId) == ["solo"] && player.currentTrack?.videoId == "solo" })
    }

    @Test("Play videos with shuffle on plays the starting video first and shuffles the rest")
    func playVideosShuffled() async {
        let player = await self.player()
        player.shuffleMode = .on
        self.run(PlayVideosCommand(), ["v1", "v2", "v3", "v4", "v5"] as NSArray, ["startingAt": 3 as NSNumber])
        #expect(player.queue.first?.videoId == "v3" && player.queue.map(\.videoId).sorted() == ["v1", "v2", "v3", "v4", "v5"])
        #expect(await self.waitUntil { player.currentTrack?.videoId == "v3" })
    }

    @Test("Play videos does not start playback once newer playback has begun")
    func playVideosYieldsToNewerPlayback() async {
        let player = await self.player(["existing"])
        self.run(PlayVideosCommand(), ["v1", "v2"] as NSArray)
        _ = player.beginMusicPlaybackIntent()
        #expect(await !self.waitUntil(timeout: .milliseconds(200)) { player.currentTrack?.videoId != "existing" })
        #expect(player.queue.map(\.videoId) == ["v1", "v2"])
    }

    @Test("Play videos replaces the queue before later commands, which apply to the new queue")
    func laterCommandsSeeNewQueue() async {
        let player = await self.player(["old1", "old2"])
        self.run(PlayVideosCommand(), ["v1", "v2", "v3"] as NSArray, ["startingAt": 2 as NSNumber])
        #expect(player.queue.map(\.videoId) == ["v1", "v2", "v3"])
        self.run(AddToQueueCommand(), ["n1"] as NSArray, ["next": true as NSNumber])
        self.run(RemoveFromQueueCommand(), "v3" as NSString)
        #expect(player.queue.map(\.videoId) == ["v1", "v2", "n1"])
        #expect(await self.waitUntil { player.currentTrack?.videoId == "v2" && player.activePlaybackQueueIndex == 1 })

        self.run(PlayTrackAtIndexCommand(), 3 as NSNumber)
        #expect(await self.waitUntil { player.currentTrack?.videoId == "n1" && player.activePlaybackQueueIndex == 2 })
    }

    @Test("Play track at index issued before PlayVideos' deferred start wins")
    func immediatePlayTrackAtIndexWins() async {
        let player = await self.player(["old"])
        self.run(PlayVideosCommand(), ["v1", "v2", "v3"] as NSArray)
        self.run(PlayTrackAtIndexCommand(), 3 as NSNumber)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(await self.waitUntil { player.currentTrack?.videoId == "v3" && player.activePlaybackQueueIndex == 2 })
    }

    @Test("Add to queue appends or inserts next without changing the current track")
    func addToQueue() async {
        let player = await self.player(["a", "b", "c"], at: 1)
        let invalid = AddToQueueCommand()
        self.run(invalid, ["v1"] as NSArray, ["next": "yes" as NSString])
        #expect(invalid.scriptErrorNumber == errAECoercionFail && invalid.scriptErrorString?.contains("boolean") == true)
        self.run(AddToQueueCommand(), ["v1", "v2"] as NSArray, ["next": true as NSNumber])
        self.run(AddToQueueCommand(), ["v3"] as NSArray)
        #expect(player.queue.map(\.videoId) == ["a", "b", "v1", "v2", "c", "v3"])
        #expect(player.currentIndex == 1 && player.currentTrack?.videoId == "b" && player.queue.last?.title == "Loading...")
    }

    @Test("Add to queue on an idle queue does not start playback, and play starts it at the first video")
    func idleQueue() async {
        let player = await self.player()
        self.run(AddToQueueCommand(), ["v1", "v2"] as NSArray)
        self.run(AddToQueueCommand(), ["n1"] as NSArray, ["next": true as NSNumber])
        #expect(player.queue.map(\.videoId) == ["v1", "n1", "v2"])
        #expect(player.currentTrack == nil && !player.isPlaying)
        self.run(PlayCommand())
        #expect(await self.waitUntil { player.currentTrack?.videoId == "v1" && player.activePlaybackQueueIndex == 0 })
    }

    @Test("Remove from queue removes every non-playing copy, matching audio recording IDs", arguments: [
        (["a", "dup", "b", "dup"], 0, "dup", ["a", "b"]),
        (["a", "dup", "b", "dup"], 1, "dup", ["a", "dup", "b"]),
        (["a", "mv"], 0, "atv", ["a"]),
    ])
    func removeFromQueue(ids: [String], index: Int, target: String, expected: [String]) async {
        let player = await self.player([], at: 0)
        await player.playQueue(ids.map { $0 == "mv" ? Song(id: "mv", title: "MV", artists: [], videoId: "mv", audioTrackVideoId: "atv") : TestFixtures.makeSong(id: $0) }, startingAt: index)
        let command = RemoveFromQueueCommand()
        self.run(command, target as NSString)
        #expect(command.scriptErrorNumber == 0)
        #expect(player.queue.map(\.videoId) == expected && player.activePlaybackQueueIndex == index)
    }

    @Test("Remove from queue refuses the playing video and unknown videos", arguments: [("a", Int(errAEEventFailed), "playing"), ("missing", -1728, "does not contain")])
    func removeFromQueueRefuses(target: String, error: Int, message: String) async {
        let player = await self.player(["a", "b"])
        let command = RemoveFromQueueCommand()
        self.run(command, target as NSString)
        #expect(command.scriptErrorNumber == error && command.scriptErrorString?.contains(message) == true)
        #expect(player.queue.map(\.videoId) == ["a", "b"])
    }

    private static func command(_ action: ScriptAction) throws -> KasetScriptCommand {
        try #require((NSClassFromString(action.rawValue) as? KasetScriptCommand.Type)?.init())
    }

    private func player(_ ids: [String] = [], at index: Int = 0) async -> PlayerService {
        let player = PlayerService()
        if !ids.isEmpty {
            await player.playQueue(ids.map { TestFixtures.makeSong(id: $0) }, startingAt: index)
        }
        PlayerService.shared = player
        return player
    }

    @discardableResult
    private func run(_ command: KasetScriptCommand, _ direct: NSObject? = nil, _ arguments: [String: NSObject] = [:]) -> String? {
        command.directParameter = direct
        command.arguments = arguments
        return command.performDefaultImplementation() as? String
    }

    private func json(_ command: KasetScriptCommand) throws -> JSON {
        try JSON(data: Data(#require(self.run(command)).utf8))
    }

    private func waitUntil(timeout: Duration = .seconds(1), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }
}

extension ScriptCommandsTests {
    @Test("Numbers too large for an integer are rejected instead of crashing")
    func hugeNumber() async {
        _ = await self.player()
        let command = PlayTrackAtIndexCommand()
        self.run(command, 1e300 as NSNumber)
        #expect(command.scriptErrorNumber == errAECoercionFail)
    }

    @Test("Player info rounds the volume", arguments: [(Double(Float(0.06)), 6.0), (0.29, 29.0), (0.57, 57.0), (1.0, 100.0)])
    func roundedVolume(volume: Double, expected: Double) async throws {
        let player = await self.player()
        let original = player.volume
        await player.setVolume(volume)
        #expect(try self.json(GetPlayerInfoCommand())["volume"].double == expected)
        await player.setVolume(original)
    }

    @Test("Player info reports music and video ad state")
    func playerInfoAdState() async throws {
        defer { YouTubePlayerService.shared = nil }
        let player = await self.player()
        #expect(try self.json(GetPlayerInfoCommand())["isAd"].bool == false)
        #expect(try !self.json(GetPlayerInfoCommand())["video"].exists)
        player.isShowingAd = true
        #expect(try self.json(GetPlayerInfoCommand())["isAd"].bool == true)

        let video = self.youtubePlayer()
        video.playback.update(playbackSample("content", progress: 2, duration: 15, configure: { $0.isAd = true }))
        let info = try self.json(GetPlayerInfoCommand())
        #expect(info["video", "videoId"].string == "content" && info["video", "title"].string == "Content")
        #expect(info["video", "isAd"].bool == true && info["video", "isPlaying"].bool == true)
        #expect(info["video", "position"].double == 2 && info["video", "duration"].double == 15)

        video.playback.update(playbackSample("content"))
        #expect(try self.json(GetPlayerInfoCommand())["video", "isAd"].bool == false)
    }

    @Test("Player info reports only the video when Music is disabled")
    func playerInfoVideoOnly() async throws {
        let settings = SettingsManager.shared
        let original = (settings.appExperience, settings.appSource)
        defer {
            (settings.appExperience, settings.appSource) = original
            YouTubePlayerService.shared = nil
        }
        _ = await self.player()
        settings.appExperience = .videoOnly
        let idle = GetPlayerInfoCommand()
        #expect(self.run(idle)?.contains("Player not available") == true)
        #expect(idle.scriptErrorString?.contains("App Mode") == true)

        self.youtubePlayer().playback.update(playbackSample("content", configure: { $0.isAd = true }))
        let command = GetPlayerInfoCommand()
        let info = try self.json(command)
        #expect(command.scriptErrorNumber == 0)
        #expect(Set(info.object.keys) == ["video"])
        #expect(info["video", "videoId"].string == "content" && info["video", "isAd"].bool == true)
    }

    private func youtubePlayer() -> YouTubePlayerService {
        let service = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController(), shouldPopOutOnNavigateAway: { false })
        YouTubePlayerService.shared = service
        service.play(video: MockYouTubeClient.makeVideo(videoId: "content", title: "Content"))
        return service
    }
}
