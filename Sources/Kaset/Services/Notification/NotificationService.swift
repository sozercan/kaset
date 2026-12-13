import AppKit
import Foundation
import Observation
import UserNotifications

@MainActor
final class NotificationService {
    private let playerService: PlayerService
    private let settingsManager: SettingsManager
    private let imageCache: ImageCache
    private let attachmentDirectory: URL
    private let logger = DiagnosticsLogger.notification
    private(set) var lastNotifiedTrackId: String?

    private var canPost: Bool {
        Bundle.main.bundleIdentifier != nil && !UITestConfig.isRunningUnitTests
    }

    init(
        playerService: PlayerService,
        settingsManager: SettingsManager = .shared,
        imageCache: ImageCache = .shared,
        attachmentDirectory: URL = URL.cachesDirectory.appending(path: "com.kaset.notification-artwork", directoryHint: .isDirectory)
    ) {
        self.playerService = playerService
        self.settingsManager = settingsManager
        self.imageCache = imageCache
        self.attachmentDirectory = attachmentDirectory
        if self.canPost {
            Task {
                do {
                    let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                    self.logger.info("Notification authorization: \(granted)")
                } catch {
                    self.logger.error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        self.observe()
    }

    private func observe() {
        if let track = self.playerService.currentTrack, track.title != "Loading...",
           self.playerService.isPlaying, track.id != self.lastNotifiedTrackId
        {
            self.lastNotifiedTrackId = track.id
            Task { await self.post(track) }
        }
        withObservationTracking {
            _ = (self.playerService.currentTrack, self.playerService.state, self.playerService.progress)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observe() }
        }
    }

    private func post(_ track: Song) async {
        guard self.canPost, self.settingsManager.showNowPlayingNotifications else { return }
        let content = await self.makeContent(for: track)
        defer {
            for attachment in content.attachments {
                try? FileManager.default.removeItem(at: attachment.url)
            }
        }
        guard self.canPost, self.settingsManager.showNowPlayingNotifications else { return }
        let request = UNNotificationRequest(identifier: "track-change-\(track.id)", content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            self.logger.error("Failed to post notification: \(error.localizedDescription)")
        }
    }

    func makeContent(for track: Song) async -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = track.title
        content.body = track.artistsDisplay.isEmpty ? "Unknown Artist" : track.artistsDisplay
        content.sound = nil
        if let attachment = await self.artworkAttachment(for: track) {
            content.attachments = [attachment]
        }
        return content
    }

    private func artworkAttachment(for track: Song) async -> UNNotificationAttachment? {
        var visited = Set<URL>()
        let urls = [track.thumbnailURL, track.fallbackThumbnailURL].compactMap(\.self)
        for url in urls where visited.insert(url).inserted {
            guard self.playerService.currentTrack?.id == track.id else { return nil }
            guard let image = await self.imageCache.image(for: url) else { continue }
            guard self.playerService.currentTrack?.id == track.id else { return nil }
            guard let fileURL = self.writeAttachment(image) else { continue }
            guard let attachment = try? UNNotificationAttachment(identifier: track.id, url: fileURL) else {
                try? FileManager.default.removeItem(at: fileURL)
                continue
            }
            return attachment
        }
        return nil
    }

    private func writeAttachment(_ image: NSImage) -> URL? {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let data = bitmap.representation(using: .png, properties: [:])
        else { return nil }
        let fileURL = self.attachmentDirectory.appending(path: UUID().uuidString).appendingPathExtension("png")
        do {
            try FileManager.default.createDirectory(at: self.attachmentDirectory, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            return fileURL
        } catch {
            return nil
        }
    }
}
