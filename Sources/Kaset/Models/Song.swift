import CoreTransferable
import Foundation

struct Song: Identifiable, Codable, Hashable {
    let id: String
    var title: String?
    var artists: [Credit]
    var album: Album?
    var duration: TimeInterval?
    var thumbnailURL: URL?
    let videoId: String
    var isPlayable = true
    var videoAvailability = VideoAvailability.unresolved
    var musicVideoType: MusicVideoType?
    var likeStatus: LikeStatus?
    var libraryMembership = LibraryMembership.unknown
    var feedbackTokens: FeedbackTokens?
    var isExplicit = false
    var playlistSetVideoId: String?
    var audioTrackVideoId: String?
    var videoCounterpartId: String?

    static func == (lhs: Song, rhs: Song) -> Bool {
        lhs.videoId == rhs.videoId
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(self.videoId)
    }

    static func unresolved(videoId: String) -> Song {
        Song(id: videoId, title: nil, artists: [], videoId: videoId)
    }

    var displayTitle: String {
        self.title ?? String(localized: "Unknown Song")
    }

    var playerTitle: String {
        self.title ?? String(localized: "Loading...")
    }

    var displayArtists: String {
        self.artists.isEmpty ? String(localized: "Unknown Artist") : self.artistsDisplay
    }

    var preferredAudioVideoId: String {
        self.audioTrackVideoId ?? self.videoId
    }

    var hasVideoContent: Bool {
        (self.musicVideoType?.hasVideoContent ?? (self.videoAvailability == .available)) || self.videoCounterpartId != nil
    }

    func replacingDisplayMetadata(title: String?, artists: [Credit], thumbnailURL: URL?) -> Song {
        var song = self
        song.title = title
        song.artists = artists
        song.thumbnailURL = thumbnailURL
        return song
    }

    var artistsDisplay: String {
        self.artists.displayText
    }

    var durationDisplay: String {
        guard let duration else { return "--:--" }
        return String(format: "%d:%02d", Int(duration) / 60, Int(duration) % 60)
    }

    var fallbackThumbnailURL: URL? {
        URL(string: "https://i.ytimg.com/vi/\(self.videoId)/hqdefault.jpg")
    }

    var wideHighQualityThumbnailURL: URL? {
        URL(string: "https://i.ytimg.com/vi/\(self.videoId)/hq720.jpg?kaset=wide-v2")
    }
}

extension Song {
    enum CodingKeys: String, CodingKey {
        case id, title, artists, album, duration, thumbnailURL, videoId, isPlayable
        case videoAvailability = "hasVideo"
        case musicVideoType, likeStatus
        case libraryMembership = "isInLibrary"
        case feedbackTokens, isExplicit
        case playlistSetVideoId, audioTrackVideoId, videoCounterpartId
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.title = try container.decodeIfPresent(String.self, forKey: .title).flatMap { ["", "Loading..."].contains($0) ? nil : $0 }
        self.artists = try container.decode([Credit].self, forKey: .artists).filter { $0 != .text("") && $0 != .text("Unknown Artist") }
        self.album = try container.decodeIfPresent(Album.self, forKey: .album).flatMap { $0.id.isBrowsable ? $0 : nil }
        self.duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration)
        self.thumbnailURL = try container.decodeIfPresent(URL.self, forKey: .thumbnailURL)
        self.videoId = try container.decode(String.self, forKey: .videoId)
        self.isPlayable = try container.decodeIfPresent(Bool.self, forKey: .isPlayable) ?? true
        self.videoAvailability = try container.decodeIfPresent(VideoAvailability.self, forKey: .videoAvailability) ?? .unresolved
        self.musicVideoType = try container.decodeIfPresent(MusicVideoType.self, forKey: .musicVideoType)
        self.likeStatus = try container.decodeIfPresent(LikeStatus.self, forKey: .likeStatus)
        self.libraryMembership = try container.decodeIfPresent(LibraryMembership.self, forKey: .libraryMembership) ?? .unknown
        self.feedbackTokens = try container.decodeIfPresent(FeedbackTokens.self, forKey: .feedbackTokens)
        self.isExplicit = try container.decodeIfPresent(Bool.self, forKey: .isExplicit) ?? false
        self.playlistSetVideoId = try container.decodeIfPresent(String.self, forKey: .playlistSetVideoId)
        self.audioTrackVideoId = try container.decodeIfPresent(String.self, forKey: .audioTrackVideoId)
        self.videoCounterpartId = try container.decodeIfPresent(String.self, forKey: .videoCounterpartId)
        if self.musicVideoType == .atv, self.videoCounterpartId == nil, self.videoAvailability == .unavailable {
            self.videoAvailability = .unresolved
        }
    }
}

extension Song: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(for: Song.self, contentType: .data)
    }
}
