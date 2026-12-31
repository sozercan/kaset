import Foundation

struct YouTubeAudioTrack: Identifiable, Hashable {
    let id: String
    let displayName: String
    let isOriginal: Bool
    let isAutoDubbed: Bool
}
