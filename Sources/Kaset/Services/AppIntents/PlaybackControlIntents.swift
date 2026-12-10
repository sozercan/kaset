import AppIntents
import Foundation

protocol TransportIntent: AudioPlaybackIntent {
    static var command: RemoteMusicCommandPayload { get }
}

extension TransportIntent {
    @MainActor
    func perform() async throws -> some IntentResult {
        try AppIntentsBridge.shared.sendTransportCommand(Self.command)
        return .result()
    }
}

protocol RatingIntent: AppIntent {
    static var rating: LikeStatus { get }
}

extension RatingIntent {
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<SongEntity> {
        try await .result(value: SongEntity(song: AppIntentsBridge.shared.rateCurrentSong(Self.rating)))
    }
}

struct TogglePlaybackIntent: TransportIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let description = IntentDescription("Pauses Kaset if it is playing, otherwise resumes playback.")
    static let command = RemoteMusicCommandPayload.togglePlayPause
}

struct PausePlaybackIntent: TransportIntent {
    static let title: LocalizedStringResource = "Pause"
    static let description = IntentDescription("Pauses playback in Kaset.")
    static let command = RemoteMusicCommandPayload.pause
}

struct ResumePlaybackIntent: TransportIntent {
    static let title: LocalizedStringResource = "Resume Playback"
    static let description = IntentDescription("Resumes playback in Kaset.")
    static let command = RemoteMusicCommandPayload.play
}

struct NextTrackIntent: TransportIntent {
    static let title: LocalizedStringResource = "Next Track"
    static let description = IntentDescription("Skips to the next track in Kaset.")
    static let command = RemoteMusicCommandPayload.trackNavigation(direction: .forward)
}

struct PreviousTrackIntent: TransportIntent {
    static let title: LocalizedStringResource = "Previous Track"
    static let description = IntentDescription("Goes back to the previous track in Kaset.")
    static let command = RemoteMusicCommandPayload.trackNavigation(direction: .backward)
}

struct GetCurrentSongIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Current Song"
    static let description = IntentDescription("Returns the song playing in Kaset.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<SongEntity> & ProvidesDialog {
        guard let song = AppIntentsBridge.shared.currentSong else {
            throw AppIntentsError.nothingPlaying
        }
        let entity = SongEntity(song: song)
        let dialog: IntentDialog = entity.artist.isEmpty
            ? "Now playing \(entity.title)."
            : "Now playing \(entity.title) by \(entity.artist)."
        return .result(value: entity, dialog: dialog)
    }
}

struct LikeCurrentSongIntent: RatingIntent {
    static let title: LocalizedStringResource = "Like Current Song"
    static let description = IntentDescription("Likes the song playing in Kaset. A song that is already liked stays liked.")
    static let rating = LikeStatus.like
}

struct DislikeCurrentSongIntent: RatingIntent {
    static let title: LocalizedStringResource = "Dislike Current Song"
    static let description = IntentDescription("Dislikes the song playing in Kaset. A song that is already disliked stays disliked.")
    static let rating = LikeStatus.dislike
}
