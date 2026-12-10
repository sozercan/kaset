import AppIntents
import Foundation

struct SongEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Song"
    static let defaultQuery = SongEntityQuery()

    let id: String
    let song: Song

    @Property(title: "Title")
    var title: String

    @Property(title: "Artist")
    var artist: String

    @Property(title: "Album")
    var album: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(self.title)", subtitle: self.artist.isEmpty ? nil : "\(self.artist)", image: self.song.thumbnailURL.map { .init(url: $0) })
    }

    init(song: Song) {
        self.id = song.videoId
        self.song = song
        self.title = song.title
        self.artist = song.artistsDisplay
        self.album = song.album?.title
    }
}

struct SongEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [SongEntity.ID]) async throws -> [SongEntity] {
        var entities: [SongEntity] = []
        for videoId in identifiers {
            await entities.append(SongEntity(song: AppIntentsBridge.shared.song(videoId: videoId) ?? .placeholder(videoId: videoId)))
        }
        return entities
    }

    @MainActor
    func entities(matching string: String) async throws -> [SongEntity] {
        try await AppIntentsBridge.shared.searchSongs(matching: string).map(SongEntity.init(song:))
    }

    @MainActor
    func suggestedEntities() async throws -> [SongEntity] {
        (AppIntentsBridge.shared.playerService?.queue ?? []).filter(\.isPlayable).prefix(25).map(SongEntity.init(song:))
    }
}

struct PlaylistEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Playlist"
    static let defaultQuery = PlaylistEntityQuery()

    let id: String
    let playlist: Playlist

    @Property(title: "Title")
    var title: String

    @Property(title: "Author")
    var author: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(self.title)", subtitle: self.author.map { "\($0)" }, image: self.playlist.thumbnailURL.map { .init(url: $0) })
    }

    init(playlist: Playlist) {
        self.id = playlist.id
        self.playlist = playlist
        self.title = playlist.title
        self.author = playlist.author?.name
    }
}

struct PlaylistEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [PlaylistEntity.ID]) async throws -> [PlaylistEntity] {
        let known = AppIntentsBridge.shared.knownPlaylists
        return identifiers.map { id in
            PlaylistEntity(playlist: known.first { $0.id == id } ?? Playlist(id: id, title: id, description: nil, thumbnailURL: nil, trackCount: nil))
        }
    }

    @MainActor
    func entities(matching string: String) async throws -> [PlaylistEntity] {
        try await AppIntentsBridge.shared.playlists(matching: string).map(PlaylistEntity.init(playlist:))
    }

    @MainActor
    func suggestedEntities() async throws -> [PlaylistEntity] {
        AppIntentsBridge.shared.knownPlaylists.map(PlaylistEntity.init(playlist:))
    }
}

struct AlbumEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Album"
    static let defaultQuery = AlbumEntityQuery()

    let id: String
    let album: Album

    @Property(title: "Title")
    var title: String

    @Property(title: "Artist")
    var artist: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(self.title)", subtitle: self.artist.isEmpty ? nil : "\(self.artist)", image: self.album.thumbnailURL.map { .init(url: $0) })
    }

    init(album: Album) {
        self.id = album.id
        self.album = album
        self.title = album.title
        self.artist = album.artistsDisplay
    }
}

struct AlbumEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [AlbumEntity.ID]) async throws -> [AlbumEntity] {
        let known = AppIntentsBridge.shared.library.playableAlbums
        return identifiers.map { id in
            AlbumEntity(album: known.first { $0.id == id } ?? Album(id: id, title: id, artists: nil, thumbnailURL: nil, year: nil, trackCount: nil))
        }
    }

    @MainActor
    func entities(matching string: String) async throws -> [AlbumEntity] {
        try await AppIntentsBridge.shared.albums(matching: string).map(AlbumEntity.init(album:))
    }

    @MainActor
    func suggestedEntities() async throws -> [AlbumEntity] {
        AppIntentsBridge.shared.library.playableAlbums.map(AlbumEntity.init(album:))
    }
}
