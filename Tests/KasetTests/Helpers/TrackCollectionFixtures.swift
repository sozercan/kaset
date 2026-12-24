import Foundation
@testable import Kaset

extension TrackCollectionDetail {
    init(playlist: Playlist, tracks: [Song], duration: String? = nil) {
        self.init(collection: .playlist(playlist), entries: tracks.map { PlaylistEntry($0) }, duration: duration)
    }

    init(album: Album, tracks: [Song], duration: String? = nil) {
        self.init(collection: .album(album), entries: tracks.map { PlaylistEntry($0) }, duration: duration)
    }
}

extension PlaylistContinuationResponse {
    init(tracks: [Song], continuationToken: String?) {
        self.init(entries: tracks.map { PlaylistEntry($0) }, continuationToken: continuationToken)
    }
}
