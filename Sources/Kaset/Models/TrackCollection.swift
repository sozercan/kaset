import Foundation

struct UploadedSongs: Hashable {
    static let browseID = "FEmusic_library_privately_owned_tracks"

    var title = String(localized: "Uploads")
    var thumbnailURL: URL?
    var trackCount: Int?
}

enum TrackCollectionID: Hashable {
    case playlist(String)
    case album(String)
    case uploads

    var browseID: String {
        switch self {
        case let .playlist(id): id.hasPrefix("VL") ? id : "VL\(id)"
        case let .album(id): id.hasPrefix("OLAK") ? "VL\(id)" : id
        case .uploads: UploadedSongs.browseID
        }
    }
}

enum TrackCollection: Hashable {
    case playlist(Playlist)
    case album(Album)
    case uploads(UploadedSongs)

    var id: TrackCollectionID {
        switch self {
        case let .playlist(playlist): .playlist(playlist.id)
        case let .album(album): .album(album.id)
        case .uploads: .uploads
        }
    }

    var playlist: Playlist? {
        guard case let .playlist(playlist) = self else { return nil }
        return playlist
    }

    var album: Album? {
        guard case let .album(album) = self else { return nil }
        return album
    }

    var title: String {
        switch self {
        case let .playlist(playlist): playlist.title
        case let .album(album): album.title
        case let .uploads(uploads): uploads.title
        }
    }

    var artists: [Artist] {
        switch self {
        case let .playlist(playlist): [playlist.author].compactMap(\.self)
        case let .album(album): album.artists
        case .uploads: []
        }
    }

    var thumbnailURL: URL? {
        get {
            switch self {
            case let .playlist(playlist): playlist.thumbnailURL
            case let .album(album): album.thumbnailURL
            case let .uploads(uploads): uploads.thumbnailURL
            }
        }
        set {
            switch self {
            case var .playlist(playlist):
                playlist.thumbnailURL = newValue
                self = .playlist(playlist)
            case var .album(album):
                album.thumbnailURL = newValue
                self = .album(album)
            case var .uploads(uploads):
                uploads.thumbnailURL = newValue
                self = .uploads(uploads)
            }
        }
    }

    var trackCount: Int? {
        get {
            switch self {
            case let .playlist(playlist): playlist.trackCount
            case let .album(album): album.trackCount
            case let .uploads(uploads): uploads.trackCount
            }
        }
        set {
            switch self {
            case var .playlist(playlist):
                playlist.trackCount = newValue
                self = .playlist(playlist)
            case var .album(album):
                album.trackCount = newValue
                self = .album(album)
            case var .uploads(uploads):
                uploads.trackCount = newValue
                self = .uploads(uploads)
            }
        }
    }

    var canDelete: Bool {
        self.playlist?.canDelete ?? false
    }

    var requiresPersonalAccountForContinuations: Bool {
        switch self {
        case let .playlist(playlist): playlist.canDelete || LikedMusicPlaylist.matches(id: playlist.id)
        case .album: false
        case .uploads: true
        }
    }
}

struct TrackCollectionDetail {
    var collection: TrackCollection
    var tracks: [Song]
    var duration: String?

    init(collection: TrackCollection, tracks: [Song], duration: String? = nil) {
        self.collection = collection
        self.tracks = tracks
        self.duration = duration
    }

    init(playlist: Playlist, tracks: [Song], duration: String? = nil) {
        self.init(collection: .playlist(playlist), tracks: tracks, duration: duration)
    }

    init(album: Album, tracks: [Song], duration: String? = nil) {
        self.init(collection: .album(album), tracks: tracks, duration: duration)
    }

    var trackCountDisplay: String {
        let count = self.collection.trackCount ?? self.tracks.count
        return count == 1 ? "1 song" : "\(count.formatted()) songs"
    }
}

struct TrackCollectionResponse {
    let detail: TrackCollectionDetail
    let continuationToken: String?
}

struct PlaylistContinuationResponse {
    let tracks: [Song]
    let continuationToken: String?
}
