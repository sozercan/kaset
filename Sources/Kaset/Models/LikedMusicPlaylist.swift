import Foundation

enum LikedMusicPlaylist {
    static var playlist: Playlist {
        Playlist(
            id: .likedMusic,
            title: String(localized: "Liked Music"),
            description: nil,
            thumbnailURL: nil,
            trackCount: nil,
            author: nil
        )
    }
}
