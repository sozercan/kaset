import Foundation

enum MusicNavigationDestination: Hashable {
    case artist(Artist)
    case album(Playlist)

    init?(_ content: URLHandler.ParsedContent) {
        switch content {
        case let .artist(id):
            guard Artist.isNavigableId(id) else { return nil }
            self = .artist(Artist(id: id, name: ""))
        case let .album(id):
            guard let album = Self.album(id) else { return nil }
            self = .album(album)
        case let .playlist(id):
            guard id.hasPrefix("OLAK"), let album = Self.album(id) else { return nil }
            self = .album(album)
        case .song, .youtubeVideo:
            return nil
        }
    }

    private static func album(_ id: String) -> Playlist? {
        let album = Playlist(id: id, title: "", description: nil, thumbnailURL: nil, trackCount: nil)
        return album.isAlbum ? album : nil
    }
}

struct MusicNavigationRequest: Equatable {
    let id = UUID()
    let destination: MusicNavigationDestination
}

@MainActor
@Observable
final class MusicNavigationRequests {
    private(set) var pending: MusicNavigationRequest?

    func request(_ destination: MusicNavigationDestination) {
        self.pending = MusicNavigationRequest(destination: destination)
    }

    func consume(_ request: MusicNavigationRequest) -> Bool {
        guard self.pending == request else { return false }
        self.pending = nil
        return true
    }
}
