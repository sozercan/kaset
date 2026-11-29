import Foundation

enum PlayerBarControl: String, CaseIterable, Identifiable, Sendable {
    case like
    case dislike
    case mixTracks
    case airPlay
    case shuffle
    case `repeat`
    case volume
    case lyrics
    case queue
    case video
    case miniPlayer

    static let playbackOptions: [PlayerBarControl] = [.lyrics, .queue, .video, .miniPlayer]

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .like: String(localized: "Like")
        case .dislike: String(localized: "Dislike")
        case .mixTracks: String(localized: "Mix tracks")
        case .airPlay: String(localized: "AirPlay")
        case .shuffle: String(localized: "Shuffle")
        case .repeat: String(localized: "Repeat")
        case .volume: String(localized: "Volume")
        case .lyrics: String(localized: "Lyrics")
        case .queue: String(localized: "Queue")
        case .video: String(localized: "Video")
        case .miniPlayer: String(localized: "Mini Player")
        }
    }
}
