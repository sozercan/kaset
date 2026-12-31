import Foundation

enum MusicNavigationDestination: Hashable {
    case artist(Artist)
    case album(Playlist)

    func matches(_ other: Self) -> Bool {
        switch (self, other) {
        case let (.artist(lhs), .artist(rhs)):
            lhs.id == rhs.id || (lhs.publicChannelId != nil && lhs.publicChannelId == rhs.publicChannelId)
        case let (.album(lhs), .album(rhs)):
            lhs.id == rhs.id || lhs.libraryTargetId == rhs.id || rhs.libraryTargetId == lhs.id
        default: false
        }
    }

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
    var albumIDs: Set<String> = []
}

@MainActor
@Observable
final class MusicNavigationRequests {
    private(set) var pending: MusicNavigationRequest?
    @ObservationIgnored private var visible: MusicNavigationRequest?

    func appeared(_ page: MusicNavigationRequest) {
        self.visible = page
    }

    func disappeared(_ page: MusicNavigationRequest) {
        if self.visible?.id == page.id { self.visible = nil }
    }

    func request(_ destination: MusicNavigationDestination) {
        if case let .album(album) = destination, let visible, PlayerBarCurrentRoute.isAlbum(album, in: visible.albumIDs) {
            self.pending = nil
        } else {
            self.pending = self.visible?.destination.matches(destination) == true ? nil : MusicNavigationRequest(destination: destination)
        }
    }

    func consume(_ request: MusicNavigationRequest) -> Bool {
        guard self.pending == request else { return false }
        self.pending = nil
        return true
    }
}
