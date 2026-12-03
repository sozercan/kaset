import Foundation

enum MusicNavigationDestination: Hashable {
    case artist(Artist)
    case album(Playlist)

    init?(_ content: URLHandler.ParsedContent) {
        switch content {
        case let .artist(id):
            guard Artist.isNavigableId(id) else { return nil }
            self = .artist(Artist(id: id, name: ""))

        case let .album(id), let .playlist(id):
            let album = Playlist(id: id, title: "", description: nil, thumbnailURL: nil, trackCount: nil)
            guard album.isAlbum else { return nil }
            self = .album(album)

        case .song, .youtubeVideo:
            return nil
        }
    }
}

struct MusicNavigationRequest: Equatable {
    let id: UUID
    let destination: MusicNavigationDestination
}
