import Foundation

struct SongLibraryState: Equatable {
    var isSaved = false
    var tokens: FeedbackTokens?
}

struct SongDetails {
    var song: Song
    var likeStatus: LikeStatus?
    var library = SongLibraryState()
}
