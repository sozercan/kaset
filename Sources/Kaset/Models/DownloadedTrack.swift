import Foundation

enum DownloadStatus: Equatable {
    case notDownloaded
    case downloading(progress: Double)
    case downloaded
    case failed(message: String)

    var isDownloaded: Bool {
        if case .downloaded = self {
            return true
        }
        return false
    }

    var isDownloading: Bool {
        if case .downloading = self {
            return true
        }
        return false
    }
}

struct DownloadedTrack: Identifiable, Codable, Hashable {
    var id: String {
        self.song.videoId
    }

    let song: Song
    let audioFileName: String
    let artworkFileName: String?
    let fileSizeBytes: Int64
    let downloadedAt: Date
    let bitrate: Int?

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: self.fileSizeBytes, countStyle: .file)
    }
}
