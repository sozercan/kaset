import Foundation

struct MusicPlaybackIntent: Equatable {
    let id = UUID()
}

struct MusicPlaybackReservation: Equatable {
    let id = UUID()
    let intent: MusicPlaybackIntent
    let queueMutation: UUID
    let queueEntryID: UUID?
    let videoID: String?
}

struct MusicAccountMutationOwner: Hashable {
    let accountID: String
    let session: UUID
}
