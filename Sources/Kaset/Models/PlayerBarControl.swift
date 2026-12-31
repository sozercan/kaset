import Foundation

protocol PlayerBarCustomizableControl: RawRepresentable, CaseIterable, Identifiable, Hashable, Sendable
    where RawValue == String, AllCases: RandomAccessCollection
{
    var displayName: String { get }
}

extension PlayerBarCustomizableControl {
    var id: String {
        self.rawValue
    }
}

enum PlayerBarControl: String, PlayerBarCustomizableControl {
    case like
    case dislike
    case mixTracks
    case airPlay
    case shuffle
    case `repeat`
    case volume
    case playbackDetails
    case lyrics
    case queue
    case video
    case miniPlayer

    static let playbackOptions: [PlayerBarControl] = [.lyrics, .queue, .video, .miniPlayer]

    var displayName: String {
        switch self {
        case .like: String(localized: "Like")
        case .dislike: String(localized: "Dislike")
        case .mixTracks: String(localized: "Mix tracks")
        case .airPlay: String(localized: "AirPlay")
        case .shuffle: String(localized: "Shuffle")
        case .repeat: String(localized: "Repeat")
        case .volume: String(localized: "Volume")
        case .playbackDetails: String(localized: "Playback Details")
        case .lyrics: String(localized: "Lyrics")
        case .queue: String(localized: "Queue")
        case .video: String(localized: "Video")
        case .miniPlayer: String(localized: "Mini Player")
        }
    }
}

enum YouTubePlayerBarControl: String, PlayerBarCustomizableControl {
    case like
    case dislike
    case seekBackward
    case seekForward
    case volume
    case fullView
    case watchLater
    case airPlay
    case captions
    case playbackSpeed
    case videoSettings
    case pictureInPicture

    static let options: [YouTubePlayerBarControl] = [
        .fullView, .watchLater, .airPlay, .captions, .playbackSpeed, .videoSettings, .pictureInPicture,
    ]

    var displayName: String {
        switch self {
        case .like: String(localized: "Like")
        case .dislike: String(localized: "Dislike")
        case .seekBackward: String(localized: "Back 30 seconds")
        case .seekForward: String(localized: "Forward 30 seconds")
        case .volume: String(localized: "Volume")
        case .fullView: String(localized: "Full view")
        case .watchLater: String(localized: "Watch Later")
        case .airPlay: String(localized: "AirPlay")
        case .captions: String(localized: "Closed captions")
        case .playbackSpeed: String(localized: "Playback speed")
        case .videoSettings: String(localized: "Video settings")
        case .pictureInPicture: String(localized: "Picture in Picture")
        }
    }
}
