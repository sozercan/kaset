import AppKit

struct ScriptCommandError: Error {
    let number: Int
    let message: String

    static func coercion(_ message: String) -> ScriptCommandError {
        ScriptCommandError(number: Int(errAECoercionFail), message: message)
    }

    static func noSuchObject(_ message: String) -> ScriptCommandError {
        ScriptCommandError(number: Int(errAENoSuchObject), message: message)
    }
}

enum ScriptAction: String, CaseIterable, Sendable {
    case play = "KasetPlayCommand"
    case playVideo = "KasetPlayVideoCommand"
    case pause = "KasetPauseCommand"
    case playPause = "KasetPlayPauseCommand"
    case nextTrack = "KasetNextTrackCommand"
    case previousTrack = "KasetPreviousTrackCommand"
    case setVolume = "KasetSetVolumeCommand"
    case toggleShuffle = "KasetToggleShuffleCommand"
    case cycleRepeat = "KasetCycleRepeatCommand"
    case toggleMute = "KasetToggleMuteCommand"
    case playerInfo = "KasetGetPlayerInfoCommand"
    case likeTrack = "KasetLikeTrackCommand"
    case dislikeTrack = "KasetDislikeTrackCommand"
    case playQueue = "KasetGetPlayQueueCommand"
    case playTrackAtIndex = "KasetPlayTrackAtIndexCommand"
    case playVideos = "KasetPlayVideosCommand"
    case addToQueue = "KasetAddToQueueCommand"
    case removeFromQueue = "KasetRemoveFromQueueCommand"

    var returnsJSON: Bool {
        self == .playerInfo || self == .playQueue
    }

    @MainActor
    func run(_ arguments: ScriptArguments) throws(ScriptCommandError) -> String? {
        switch self {
        case .play: try Self.spawn { player in
                if player.hasNoLoadedMusicPlayback, !player.queueEntries.isEmpty {
                    await player.playFromQueue(at: player.currentIndex)
                } else {
                    await player.resume()
                }
            }
        case .playVideo: try Self.playVideo(arguments.videoID())
        case .pause: try Self.spawn { await $0.pause() }
        case .playPause: try Self.spawn { await $0.playPause() }
        case .nextTrack: try Self.spawn { await $0.next() }
        case .previousTrack: try Self.spawn { await $0.previous() }
        case .toggleMute: try Self.spawn { await $0.toggleMute() }
        case .setVolume:
            let volume = try arguments.integer("Volume must be an integer between 0 and 100.")
            try Self.spawn { await $0.setVolume(Double(max(0, min(100, volume))) / 100) }
        case .toggleShuffle: try Self.player().toggleShuffle()
        case .cycleRepeat: try Self.player().cycleRepeatMode()
        case .likeTrack: try Self.player().likeCurrentTrack()
        case .dislikeTrack: try Self.player().dislikeCurrentTrack()
        case .playerInfo: return try Self.playerInfo()
        case .playQueue: return try Self.playQueue(Self.player())
        case .playTrackAtIndex: try Self.playTrack(at: arguments.integer("Track index must be an integer."))
        case .playVideos: try Self.playVideos(arguments)
        case .addToQueue: try Self.addToQueue(arguments)
        case .removeFromQueue: try Self.removeFromQueue(arguments.videoID())
        }
        return nil
    }

    @MainActor
    private static func player() throws(ScriptCommandError) -> PlayerService {
        guard SettingsManager.shared.appExperience.includesMusic else {
            throw .noSuchObject("YouTube Music is disabled in Kaset's App Mode settings. Change App Mode to enable Music commands.")
        }
        guard let player = PlayerService.shared else {
            throw .noSuchObject("Player service not initialized. Please wait for the app to fully launch.")
        }
        return player
    }

    @MainActor
    private static func spawn(_ operation: @escaping @MainActor (PlayerService) async -> Void) throws(ScriptCommandError) {
        let player = try self.player()
        Task {
            guard SettingsManager.shared.appExperience.includesMusic else { return }
            await operation(player)
        }
    }

    @MainActor
    private static func playVideo(_ videoID: String) throws(ScriptCommandError) {
        let player = try self.player()
        let intent = player.beginMusicPlaybackIntent()
        try self.spawn { await $0.playWithRadio(song: .placeholder(videoId: videoID), intent: intent) }
    }

    @MainActor
    private static func playTrack(at index: Int) throws(ScriptCommandError) {
        let player = try self.player()
        let count = player.queueEntries.count
        let offset = try ScriptArguments.offset(index, count: count, "The queue contains \(count) tracks.")
        guard let entryID = player.queueEntries[safe: offset]?.id else { return }
        let reservation = player.reserveMusicPlaybackIntent()
        try self.spawn { player in
            guard let intent = player.claimMusicPlaybackIntent(reservation, queueEntryID: entryID) else { return }
            await player.playFromQueue(entryID: entryID, intent: intent)
        }
    }

    @MainActor
    private static func playVideos(_ arguments: ScriptArguments) throws(ScriptCommandError) {
        let videoIDs = try arguments.videoIDs()
        let start = try arguments.optionalInteger("startingAt", default: 1, "Starting index must be an integer.")
        let offset = try ScriptArguments.offset(start, count: videoIDs.count, "The list contains \(videoIDs.count) videos.")
        let player = try self.player()
        guard let queue = player.queueLoader.installQueue(
            videoIDs.map(Song.placeholder(videoId:)),
            startingAt: offset,
            deferringSmartShuffleFill: false,
            intent: player.beginMusicPlaybackIntent()
        ) else { return }
        try self.spawn { _ = await $0.queueLoader.startInstalledQueue(queue) }
    }

    @MainActor
    private static func addToQueue(_ arguments: ScriptArguments) throws(ScriptCommandError) {
        let songs = try arguments.videoIDs().map(Song.placeholder(videoId:))
        let playNext = try arguments.optionalBool("next", "The next parameter must be a boolean.")
        let player = try self.player()
        if playNext {
            player.queueEditor.insertNextInQueue(songs)
        } else {
            player.appendToQueue(songs)
        }
    }

    @MainActor
    private static func removeFromQueue(_ videoID: String) throws(ScriptCommandError) {
        let player = try self.player()
        let matches = player.queueEntries.filter { $0.song.videoId == videoID || $0.song.preferredAudioVideoId == videoID }
        let removable = Set(matches.map(\.id)).subtracting([player.queueEntryIDOwningCurrentPlayback].compactMap(\.self))
        guard !removable.isEmpty else {
            if matches.isEmpty {
                throw .noSuchObject("The queue does not contain a video with that ID.")
            }
            throw ScriptCommandError(number: Int(errAEEventFailed), message: "Cannot remove the video that is playing.")
        }
        player.queueEditor.removeFromQueue(entryIDs: removable)
    }

    @MainActor
    private static func playerInfo() throws(ScriptCommandError) -> String {
        let video = self.videoJSON()
        if !SettingsManager.shared.appExperience.includesMusic, let video {
            return self.string(["video": video])
        }
        let player = try self.player()
        let repeating = switch player.repeatMode {
        case .off: "off"
        case .all: "all"
        case .one: "one"
        }
        let likeStatus = switch player.currentTrackLikeStatus {
        case .like: "liked"
        case .dislike: "disliked"
        case .indifferent: "none"
        }
        var fields: [String: JSON] = [
            "isPlaying": .bool(player.isPlaying),
            "isPaused": .bool(player.state == .paused),
            "position": .number(player.progress),
            "duration": .number(player.duration),
            "volume": .number(Double(Int(player.volume * 100))),
            "shuffling": .bool(player.shuffleEnabled),
            "repeating": .string(repeating),
            "muted": .bool(player.isMuted),
            "likeStatus": .string(likeStatus),
            "isAd": .bool(player.isShowingAd),
        ]
        fields["currentTrack"] = player.currentTrack.map { self.trackJSON($0, includesAudioID: false) }
        fields["video"] = video
        return self.string(.object(fields))
    }

    @MainActor
    private static func videoJSON() -> JSON? {
        guard let service = YouTubePlayerService.shared, let video = service.currentVideo else { return nil }
        return [
            "isPlaying": .bool(service.isPlaying),
            "isAd": .bool(service.isShowingAd),
            "position": .number(service.progress),
            "duration": .number(service.duration),
            "videoId": .string(video.videoId),
            "title": .string(video.title),
            "channel": .string(video.channelName ?? ""),
        ]
    }

    @MainActor
    private static func playQueue(_ player: PlayerService) -> String {
        self.string([
            "currentIndex": .number(Double(player.activePlaybackQueueIndex.map { $0 + 1 } ?? 0)),
            "tracks": .array(player.queue.map { self.trackJSON($0, includesAudioID: true) }),
        ])
    }

    private static func trackJSON(_ track: Song, includesAudioID: Bool) -> JSON {
        var fields: [String: JSON] = [
            "name": .string(track.title),
            "artist": .string(track.artistsDisplay),
            "artistId": .string(track.artists.lazy.compactMap(\.publicChannelId).first ?? ""),
            "album": .string(track.album?.title ?? ""),
            "albumId": .string(track.album.flatMap { $0.hasNavigableId ? $0.id : nil } ?? ""),
            "duration": .number(track.duration ?? 0),
            "videoId": .string(track.videoId),
            "artworkURL": .string(track.thumbnailURL?.absoluteString ?? ""),
        ]
        if includesAudioID {
            fields["audioVideoId"] = .string(track.preferredAudioVideoId)
        }
        return .object(fields)
    }

    private static func string(_ json: JSON) -> String {
        (try? json.data()).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

struct ScriptArguments: Sendable {
    let direct: JSON
    let named: JSON

    init(command: NSScriptCommand) {
        self.direct = command.directParameter.map(JSON.init(any:)) ?? .null
        self.named = JSON(any: command.evaluatedArguments ?? [:])
    }

    func integer(_ message: String) throws(ScriptCommandError) -> Int {
        guard let value = Self.integer(self.direct) else { throw .coercion(message) }
        return value
    }

    func optionalInteger(_ key: String, default value: Int, _ message: String) throws(ScriptCommandError) -> Int {
        guard self.named[key].exists else { return value }
        guard let integer = Self.integer(self.named[key]) else { throw .coercion(message) }
        return integer
    }

    func optionalBool(_ key: String, _ message: String) throws(ScriptCommandError) -> Bool {
        guard self.named[key].exists else { return false }
        guard let bool = self.named[key].bool else { throw .coercion(message) }
        return bool
    }

    func videoID() throws(ScriptCommandError) -> String {
        guard let videoID = Self.videoID(self.direct) else {
            throw .coercion("Video ID must be a non-empty string of letters, digits, - and _.")
        }
        return videoID
    }

    func videoIDs() throws(ScriptCommandError) -> [String] {
        let values = self.direct.string == nil ? self.direct.array : [self.direct]
        let videoIDs = values.compactMap(Self.videoID)
        guard !videoIDs.isEmpty, videoIDs.count == values.count else {
            throw .coercion("Video IDs must be a non-empty list of video IDs (letters, digits, - and _).")
        }
        return videoIDs
    }

    static func offset(_ index: Int, count: Int, _ description: String) throws(ScriptCommandError) -> Int {
        guard index >= 1, index <= count else { throw .noSuchObject("Index out of bounds. \(description)") }
        return index - 1
    }

    private static func integer(_ value: JSON) -> Int? {
        guard case let .number(number) = value, number == number.rounded() else { return nil }
        return Int(number)
    }

    private static let videoIDCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

    private static func videoID(_ value: JSON) -> String? {
        guard let videoID = value.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !videoID.isEmpty,
              videoID.unicodeScalars.allSatisfy(Self.videoIDCharacters.contains)
        else { return nil }
        return videoID
    }
}

class KasetScriptCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        guard let action = ScriptAction(rawValue: NSStringFromClass(type(of: self))) else { return nil }
        let arguments = ScriptArguments(command: self)
        let result = MainActor.assumeIsolated { () -> Result<String?, ScriptCommandError> in
            do throws(ScriptCommandError) {
                return try .success(action.run(arguments))
            } catch {
                return .failure(error)
            }
        }
        switch result {
        case let .success(output):
            return output
        case let .failure(error):
            DiagnosticsLogger.scripting.error("\(String(describing: action)) command failed: \(error.message)")
            self.scriptErrorNumber = error.number
            self.scriptErrorString = error.message
            return action.returnsJSON ? "{\"error\": \"Player not available\"}" : nil
        }
    }
}

@objc(KasetPlayCommand)
final class PlayCommand: KasetScriptCommand {}
@objc(KasetPlayVideoCommand)
final class PlayVideoCommand: KasetScriptCommand {}
@objc(KasetPauseCommand)
final class PauseCommand: KasetScriptCommand {}
@objc(KasetPlayPauseCommand)
final class PlayPauseCommand: KasetScriptCommand {}
@objc(KasetNextTrackCommand)
final class NextTrackCommand: KasetScriptCommand {}
@objc(KasetPreviousTrackCommand)
final class PreviousTrackCommand: KasetScriptCommand {}
@objc(KasetSetVolumeCommand)
final class SetVolumeCommand: KasetScriptCommand {}
@objc(KasetToggleShuffleCommand)
final class ToggleShuffleCommand: KasetScriptCommand {}
@objc(KasetCycleRepeatCommand)
final class CycleRepeatCommand: KasetScriptCommand {}
@objc(KasetToggleMuteCommand)
final class ToggleMuteCommand: KasetScriptCommand {}
@objc(KasetGetPlayerInfoCommand)
final class GetPlayerInfoCommand: KasetScriptCommand {}
@objc(KasetLikeTrackCommand)
final class LikeTrackCommand: KasetScriptCommand {}
@objc(KasetDislikeTrackCommand)
final class DislikeTrackCommand: KasetScriptCommand {}
@objc(KasetGetPlayQueueCommand)
final class GetPlayQueueCommand: KasetScriptCommand {}
@objc(KasetPlayTrackAtIndexCommand)
final class PlayTrackAtIndexCommand: KasetScriptCommand {}
@objc(KasetPlayVideosCommand)
final class PlayVideosCommand: KasetScriptCommand {}
@objc(KasetAddToQueueCommand)
final class AddToQueueCommand: KasetScriptCommand {}
@objc(KasetRemoveFromQueueCommand)
final class RemoveFromQueueCommand: KasetScriptCommand {}
