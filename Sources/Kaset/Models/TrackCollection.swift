import Foundation

struct UploadedSongs: Hashable {
    static let browseID = "FEmusic_library_privately_owned_tracks"

    var title = String(localized: "Uploads")
    var thumbnailURL: URL?
    var trackCount: Int?
}

enum TrackCollectionID: Hashable {
    case playlist(PlaylistID)
    case album(AlbumID)
    case uploads

    var browseID: String {
        switch self {
        case let .playlist(id): id.browseID
        case let .album(id): id.browseID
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

    var displayTitle: String {
        switch self {
        case let .playlist(playlist): playlist.displayTitle
        case let .album(album): album.displayTitle
        case let .uploads(uploads): uploads.title
        }
    }

    var artists: [Credit] {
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

    var canChangeLibraryMembership: Bool {
        switch self {
        case let .playlist(playlist): !playlist.id.isSystemList
        case let .album(album): album.libraryTargetId != nil
        case .uploads: false
        }
    }

    var requiresPersonalAccountForContinuations: Bool {
        switch self {
        case let .playlist(playlist): playlist.canDelete || playlist.id == .likedMusic
        case .album: false
        case .uploads: true
        }
    }
}

struct TrackCollectionDetail {
    var collection: TrackCollection
    var entries: [PlaylistEntry]
    var duration: String?

    init(collection: TrackCollection, entries: [PlaylistEntry], duration: String? = nil) {
        self.collection = collection
        self.entries = entries
        self.duration = duration
    }

    var tracks: [Song] {
        self.entries.map(\.song)
    }

    var credits: [Credit] {
        self.collection.artists.isEmpty ? self.tracks.flatMap(\.artists).unique : self.collection.artists.unique
    }

    var trackCountDisplay: String {
        let count = self.collection.trackCount ?? self.entries.count
        return count == 1 ? "1 song" : "\(count.formatted()) songs"
    }
}

struct TrackCollectionResponse {
    let detail: TrackCollectionDetail
    let continuationToken: String?
}

struct PlaylistContinuationResponse {
    let entries: [PlaylistEntry]
    let continuationToken: String?
}
