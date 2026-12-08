import Foundation
import Observation

@MainActor
@Observable
final class NowPlayingTextExportService {
    static let shared = NowPlayingTextExportService()

    private let logger = DiagnosticsLogger.player
    private let settings: SettingsManager
    @ObservationIgnored private var playerService: PlayerService?
    @ObservationIgnored private var observationGeneration: UInt64 = 0

    private(set) var selectedFileURL: URL?
    private(set) var lastWrittenContents: String?
    private(set) var lastWriteError: String?

    init(settings: SettingsManager = .shared) {
        self.settings = settings
        self.selectedFileURL = Self.resolveDisplayURL(bookmark: settings.nowPlayingTextExportBookmark)
    }

    var isConfigured: Bool {
        self.playerService != nil
    }

    func configure(playerService: PlayerService) {
        guard self.playerService == nil else { return }
        self.playerService = playerService
        self.selectedFileURL = Self.resolveDisplayURL(bookmark: self.settings.nowPlayingTextExportBookmark)
        self.restartObservation()
        self.writeNowPlayingFile()
    }

    func refresh() {
        self.selectedFileURL = Self.resolveDisplayURL(bookmark: self.settings.nowPlayingTextExportBookmark)
        self.lastWrittenContents = nil
        self.writeNowPlayingFile()
    }

    func preview() -> String {
        let snapshot = self.currentSnapshot() ?? NowPlayingTrackSnapshot(
            title: "Title",
            artist: "Artist",
            album: "Album",
            duration: 215,
            state: Self.stateText(for: .playing),
            source: String(localized: "Music", bundle: AppLocalization.bundle)
        )
        return NowPlayingTextTemplate.render(self.settings.nowPlayingTextExportTemplate, snapshot: snapshot)
    }

    func contents(for snapshot: NowPlayingTrackSnapshot?) -> String {
        guard self.settings.nowPlayingTextExportEnabled else { return "" }
        guard let snapshot else { return "" }
        return NowPlayingTextTemplate.render(self.settings.nowPlayingTextExportTemplate, snapshot: snapshot)
    }

    func writeNowPlayingFile() {
        guard self.settings.nowPlayingTextExportEnabled else { return }

        let snapshot = self.currentSnapshot()
        guard snapshot != nil || self.settings.nowPlayingTextExportClearOnStop else { return }

        guard let target = self.resolvedTarget() else {
            self.lastWrittenContents = nil
            self.lastWriteError = String(localized: "Choose a text file to write to", bundle: AppLocalization.bundle)
            return
        }
        defer { target.stopAccessingSecurityScopedResource() }

        let contents = self.contents(for: snapshot)
        guard contents != self.lastWrittenContents else { return }

        do {
            try Self.write(contents, to: target)
            self.lastWrittenContents = contents
            self.lastWriteError = nil
        } catch {
            self.lastWrittenContents = nil
            self.lastWriteError = error.localizedDescription
            self.logger.error("Now playing text export failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func currentSnapshot() -> NowPlayingTrackSnapshot? {
        guard let player = self.playerService else { return nil }
        guard let track = player.currentTrack else { return nil }
        guard player.state != .idle else { return nil }
        if player.state == .ended, self.settings.nowPlayingTextExportClearOnStop {
            return nil
        }

        return NowPlayingTrackSnapshot(
            title: track.title,
            artist: track.artistsDisplay,
            album: track.album?.title ?? "",
            duration: player.duration > 0 ? player.duration : track.duration,
            state: Self.stateText(for: player.state),
            source: String(localized: "Music", bundle: AppLocalization.bundle),
            url: "https://music.youtube.com/watch?v=\(track.videoId)"
        )
    }

    nonisolated static func stateText(for state: PlayerService.PlaybackState) -> String {
        switch state {
        case .playing: String(localized: "Playing", bundle: AppLocalization.bundle)
        case .paused: String(localized: "Paused", bundle: AppLocalization.bundle)
        case .buffering: String(localized: "Buffering", bundle: AppLocalization.bundle)
        case .loading: String(localized: "Loading", bundle: AppLocalization.bundle)
        case .idle, .ended, .error: String(localized: "Stopped", bundle: AppLocalization.bundle)
        }
    }

    static func fileExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    static func write(_ contents: String, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try contents.write(to: url, atomically: true, encoding: .utf8)
    }

    static func createFileIfNeeded(at url: URL) throws {
        guard !self.fileExists(at: url) else { return }
        try self.write("", to: url)
    }

    private func resolvedTarget() -> URL? {
        guard let bookmark = self.settings.nowPlayingTextExportBookmark else { return nil }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return nil }
        guard url.startAccessingSecurityScopedResource() else { return nil }
        if isStale, let refreshed = try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            self.settings.nowPlayingTextExportBookmark = refreshed
        }
        return url
    }

    private static func resolveDisplayURL(bookmark: Data?) -> URL? {
        guard let bookmark else { return nil }
        var isStale = false
        return try? URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
    }

    private func restartObservation() {
        self.observationGeneration &+= 1
        self.observe(generation: self.observationGeneration)
    }

    private func observe(generation: UInt64) {
        guard self.playerService != nil else { return }

        withObservationTracking {
            _ = self.playerService?.currentTrack?.videoId
            _ = self.playerService?.currentTrack?.title
            _ = self.playerService?.currentTrack?.artistsDisplay
            _ = self.playerService?.state
            _ = self.playerService?.duration
            _ = self.settings.nowPlayingTextExportEnabled
            _ = self.settings.nowPlayingTextExportTemplate
            _ = self.settings.nowPlayingTextExportClearOnStop
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.observationGeneration == generation else { return }
                self.writeNowPlayingFile()
                self.observe(generation: generation)
            }
        }
    }
}
