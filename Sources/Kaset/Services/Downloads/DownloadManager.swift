import Foundation
import Observation

@MainActor
@Observable
final class DownloadManager {
    struct ActiveDownload: Identifiable {
        let song: Song
        var progress: Double
        var id: String {
            self.song.videoId
        }
    }

    struct FailedDownload: Identifiable {
        let song: Song
        let message: String
        var id: String {
            self.song.videoId
        }
    }

    static let shared = DownloadManager()

    private(set) var downloadedTracks: [DownloadedTrack] = []
    private(set) var activeDownloads: [String: ActiveDownload] = [:]
    private(set) var failedDownloads: [String: FailedDownload] = [:]

    @ObservationIgnored private let baseDirectory: URL
    @ObservationIgnored private let urlSession: URLSession
    @ObservationIgnored private let streamResolver: any StreamURLResolving
    @ObservationIgnored private let useWebAudioDownloader: Bool
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var pendingQueue: [Song] = []
    @ObservationIgnored private let maxConcurrentDownloads = 3

    init(
        baseDirectory: URL = DownloadManager.defaultDirectory,
        urlSession: URLSession = .shared,
        streamResolver: any StreamURLResolving = StreamURLResolver(),
        useWebAudioDownloader: Bool = true
    ) {
        self.baseDirectory = baseDirectory
        self.urlSession = urlSession
        self.streamResolver = streamResolver
        self.useWebAudioDownloader = useWebAudioDownloader
        self.ensureDirectories()
        self.loadIndex()
    }

    static var defaultDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("Kaset/Downloads", isDirectory: true)
    }

    var totalStorageBytes: Int64 {
        self.downloadedTracks.reduce(0) { $0 + $1.fileSizeBytes }
    }

    var formattedTotalStorage: String {
        ByteCountFormatter.string(fromByteCount: self.totalStorageBytes, countStyle: .file)
    }

    var sortedActiveDownloads: [ActiveDownload] {
        self.activeDownloads.values.sorted { $0.song.title < $1.song.title }
    }

    var sortedFailedDownloads: [FailedDownload] {
        self.failedDownloads.values.sorted { $0.song.title < $1.song.title }
    }

    func status(for videoId: String) -> DownloadStatus {
        if self.isDownloaded(videoId) {
            return .downloaded
        }
        if let active = self.activeDownloads[videoId] {
            return .downloading(progress: active.progress)
        }
        if let failed = self.failedDownloads[videoId] {
            return .failed(message: failed.message)
        }
        return .notDownloaded
    }

    func isDownloaded(_ videoId: String) -> Bool {
        self.downloadedTracks.contains { $0.song.videoId == videoId }
    }

    func track(for videoId: String) -> DownloadedTrack? {
        self.downloadedTracks.first { $0.song.videoId == videoId }
    }

    func localAudioURL(for videoId: String) -> URL? {
        guard let track = self.track(for: videoId) else { return nil }
        let url = self.audioDirectory.appendingPathComponent(track.audioFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func localArtworkURL(for videoId: String) -> URL? {
        guard let track = self.track(for: videoId), let artworkFileName = track.artworkFileName else { return nil }
        let url = self.artworkDirectory.appendingPathComponent(artworkFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func download(song: Song) {
        let videoId = song.videoId
        guard !videoId.isEmpty, !self.isDownloaded(videoId), self.activeDownloads[videoId] == nil else { return }
        self.failedDownloads.removeValue(forKey: videoId)
        self.activeDownloads[videoId] = ActiveDownload(song: song, progress: 0)
        if self.tasks.count >= self.maxConcurrentDownloads {
            if !self.pendingQueue.contains(where: { $0.videoId == videoId }) {
                self.pendingQueue.append(song)
            }
            return
        }
        self.startDownloadTask(for: song)
    }

    func download(songs: [Song]) {
        for song in songs where song.isPlayable {
            self.download(song: song)
        }
    }

    func cancelDownload(videoId: String) {
        self.pendingQueue.removeAll { $0.videoId == videoId }
        self.tasks[videoId]?.cancel()
        self.tasks.removeValue(forKey: videoId)
        self.activeDownloads.removeValue(forKey: videoId)
        self.failedDownloads.removeValue(forKey: videoId)
        self.drainQueue()
    }

    func removeDownload(videoId: String) {
        self.cancelDownload(videoId: videoId)
        guard let index = self.downloadedTracks.firstIndex(where: { $0.song.videoId == videoId }) else { return }
        let removed = self.downloadedTracks.remove(at: index)
        try? FileManager.default.removeItem(at: self.audioDirectory.appendingPathComponent(removed.audioFileName))
        if let artworkFileName = removed.artworkFileName {
            try? FileManager.default.removeItem(at: self.artworkDirectory.appendingPathComponent(artworkFileName))
        }
        self.saveIndex()
    }

    func removeAllDownloads() {
        for videoId in Array(self.tasks.keys) {
            self.tasks[videoId]?.cancel()
        }
        self.tasks.removeAll()
        self.pendingQueue.removeAll()
        self.activeDownloads.removeAll()
        self.failedDownloads.removeAll()
        for track in self.downloadedTracks {
            try? FileManager.default.removeItem(at: self.audioDirectory.appendingPathComponent(track.audioFileName))
            if let artworkFileName = track.artworkFileName {
                try? FileManager.default.removeItem(at: self.artworkDirectory.appendingPathComponent(artworkFileName))
            }
        }
        self.downloadedTracks.removeAll()
        self.saveIndex()
    }

    func clearFailure(videoId: String) {
        self.failedDownloads.removeValue(forKey: videoId)
    }

    private func startDownloadTask(for song: Song) {
        let videoId = song.videoId
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performDownload(song: song)
            self.tasks.removeValue(forKey: videoId)
            self.drainQueue()
        }
        self.tasks[videoId] = task
    }

    private func drainQueue() {
        while self.tasks.count < self.maxConcurrentDownloads, !self.pendingQueue.isEmpty {
            let nextSong = self.pendingQueue.removeFirst()
            guard self.activeDownloads[nextSong.videoId] != nil else { continue }
            self.startDownloadTask(for: nextSong)
        }
    }

    private func performDownload(song: Song) async {
        let videoId = song.videoId
        let audioFileName = "\(Self.sanitizedFileName(videoId)).m4a"
        let destinationURL = self.audioDirectory.appendingPathComponent(audioFileName)
        let tempURL = self.audioDirectory.appendingPathComponent("\(Self.sanitizedFileName(videoId)).part")

        do {
            let fileSize: Int64
            var resolvedDuration: TimeInterval?
            var resolvedBitrate: Int?

            if self.useWebAudioDownloader {
                do {
                    let (bytes, duration) = try await WebAudioDownloader().downloadAudio(
                        videoId: song.preferredAudioVideoId,
                        to: tempURL
                    ) { [weak self] progress in
                        self?.activeDownloads[videoId]?.progress = progress
                    }
                    fileSize = bytes
                    resolvedDuration = duration
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    DiagnosticsLogger.player.info("WebAudioDownloader fallback to InnerTube for \(videoId): \(error.localizedDescription)")
                    let preferHigh = SettingsManager.shared.playbackAudioQuality == .high
                    let stream = try await self.streamResolver.resolveAudioStream(
                        videoId: song.preferredAudioVideoId,
                        preferHighQuality: preferHigh
                    )
                    try Task.checkCancellation()
                    fileSize = try await self.downloadFile(
                        from: stream.url,
                        userAgent: stream.userAgent,
                        expectedLength: stream.contentLength,
                        to: tempURL,
                        videoId: videoId
                    )
                    resolvedDuration = stream.durationSeconds
                    resolvedBitrate = stream.bitrate
                }
            } else {
                let preferHigh = SettingsManager.shared.playbackAudioQuality == .high
                let stream = try await self.streamResolver.resolveAudioStream(
                    videoId: song.preferredAudioVideoId,
                    preferHighQuality: preferHigh
                )
                try Task.checkCancellation()
                fileSize = try await self.downloadFile(
                    from: stream.url,
                    userAgent: stream.userAgent,
                    expectedLength: stream.contentLength,
                    to: tempURL,
                    videoId: videoId
                )
                resolvedDuration = stream.durationSeconds
                resolvedBitrate = stream.bitrate
            }
            try Task.checkCancellation()

            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: destinationURL)

            let artworkFileName = await self.downloadArtwork(for: song)
            var storedSong = song
            if storedSong.duration == nil, let resolvedDuration {
                storedSong.duration = resolvedDuration
            }

            let record = DownloadedTrack(
                song: storedSong,
                audioFileName: audioFileName,
                artworkFileName: artworkFileName,
                fileSizeBytes: fileSize,
                downloadedAt: Date(),
                bitrate: resolvedBitrate
            )
            self.activeDownloads.removeValue(forKey: videoId)
            self.downloadedTracks.removeAll { $0.song.videoId == videoId }
            self.downloadedTracks.insert(record, at: 0)
            self.saveIndex()
            HapticService.success()
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: tempURL)
            self.activeDownloads.removeValue(forKey: videoId)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            self.activeDownloads.removeValue(forKey: videoId)
            self.failedDownloads[videoId] = FailedDownload(song: song, message: error.localizedDescription)
            DiagnosticsLogger.player.error("Offline download failed for \(videoId): \(error.localizedDescription)")
            HapticService.error()
        }
    }

    private func downloadFile(
        from url: URL,
        userAgent: String,
        expectedLength: Int64?,
        to tempURL: URL,
        videoId: String
    ) async throws -> Int64 {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("https://music.youtube.com/", forHTTPHeaderField: "Referer")
        let (bytes, response) = try await self.urlSession.bytes(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 403 || http.statusCode == 416,
           let expectedLength, expectedLength > 0
        {
            return try await self.downloadFileChunked(
                from: url,
                userAgent: userAgent,
                totalBytes: expectedLength,
                to: tempURL,
                videoId: videoId
            )
        }
        if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }

        let totalBytes = max(expectedLength ?? 0, response.expectedContentLength)
        if FileManager.default.fileExists(atPath: tempURL.path) {
            try FileManager.default.removeItem(at: tempURL)
        }
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: tempURL)
        defer { try? handle.close() }

        var buffer = Data()
        buffer.reserveCapacity(65536)
        var receivedBytes: Int64 = 0
        var lastProgressUpdate = ContinuousClock.now

        for try await byte in bytes {
            try Task.checkCancellation()
            buffer.append(byte)
            receivedBytes += 1
            if buffer.count >= 65536 {
                try handle.write(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
                let now = ContinuousClock.now
                if totalBytes > 0, now - lastProgressUpdate >= .milliseconds(120) {
                    let progress = min(1, Double(receivedBytes) / Double(totalBytes))
                    self.activeDownloads[videoId]?.progress = progress
                    lastProgressUpdate = now
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
        }
        guard receivedBytes > 0 else {
            throw URLError(.zeroByteResource)
        }
        self.activeDownloads[videoId]?.progress = 1
        return receivedBytes
    }

    private func downloadFileChunked(
        from url: URL,
        userAgent: String,
        totalBytes: Int64,
        to tempURL: URL,
        videoId: String
    ) async throws -> Int64 {
        if FileManager.default.fileExists(atPath: tempURL.path) {
            try FileManager.default.removeItem(at: tempURL)
        }
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: tempURL)
        defer { try? handle.close() }

        let chunkSize: Int64 = 524_288
        var offset: Int64 = 0
        while offset < totalBytes {
            try Task.checkCancellation()
            let end = min(offset + chunkSize - 1, totalBytes - 1)
            var request = URLRequest(url: url)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
            request.setValue("https://music.youtube.com/", forHTTPHeaderField: "Referer")
            request.setValue("bytes=\(offset)-\(end)", forHTTPHeaderField: "Range")
            let (data, response) = try await self.urlSession.data(for: request)
            if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            guard !data.isEmpty else { break }
            try handle.write(contentsOf: data)
            offset += Int64(data.count)
            self.activeDownloads[videoId]?.progress = min(1, Double(offset) / Double(totalBytes))
        }
        guard offset > 0 else {
            throw URLError(.zeroByteResource)
        }
        self.activeDownloads[videoId]?.progress = 1
        return offset
    }

    private func downloadArtwork(for song: Song) async -> String? {
        guard let sourceURL = song.thumbnailURL?.highQualityThumbnailURL ?? song.fallbackThumbnailURL else {
            return nil
        }
        do {
            let (data, response) = try await self.urlSession.data(from: sourceURL)
            if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
                return nil
            }
            guard !data.isEmpty else { return nil }
            let fileName = "\(Self.sanitizedFileName(song.videoId)).jpg"
            let destination = self.artworkDirectory.appendingPathComponent(fileName)
            try data.write(to: destination, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    private var indexURL: URL {
        self.baseDirectory.appendingPathComponent("index.json")
    }

    private var audioDirectory: URL {
        self.baseDirectory.appendingPathComponent("audio", isDirectory: true)
    }

    private var artworkDirectory: URL {
        self.baseDirectory.appendingPathComponent("artwork", isDirectory: true)
    }

    private func ensureDirectories() {
        try? FileManager.default.createDirectory(at: self.audioDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: self.artworkDirectory, withIntermediateDirectories: true)
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: self.indexURL),
              let decoded = try? JSONDecoder().decode([DownloadedTrack].self, from: data)
        else { return }
        self.downloadedTracks = decoded.filter { track in
            FileManager.default.fileExists(atPath: self.audioDirectory.appendingPathComponent(track.audioFileName).path)
        }
    }

    private func saveIndex() {
        self.ensureDirectories()
        guard let data = try? JSONEncoder().encode(self.downloadedTracks) else { return }
        try? data.write(to: self.indexURL, options: .atomic)
    }

    private static func sanitizedFileName(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }.map(String.init).joined()
    }
}
