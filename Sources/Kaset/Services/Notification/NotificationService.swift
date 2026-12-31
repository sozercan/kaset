import Foundation
import Observation
import UserNotifications

@MainActor
final class NotificationService {
    private let playerService: PlayerService
    private let settingsManager: SettingsManager
    private let loadArtwork: @MainActor (Song) async -> URL?
    private let deliverRequest: (@MainActor (UNNotificationRequest) async throws -> Void)?
    private let logger = DiagnosticsLogger.notification
    private var postTask: Task<Void, Never>?
    private(set) var lastNotifiedTrackId: String?

    private var canPost: Bool {
        self.deliverRequest != nil || (Bundle.main.bundleIdentifier != nil && !UITestConfig.isRunningUnitTests)
    }

    init(
        playerService: PlayerService,
        settingsManager: SettingsManager = .shared,
        loadArtwork: @escaping @MainActor (Song) async -> URL? = { await NotificationArtworkProvider().artworkFile(for: $0) },
        deliverRequest: (@MainActor (UNNotificationRequest) async throws -> Void)? = nil
    ) {
        self.playerService = playerService
        self.settingsManager = settingsManager
        self.loadArtwork = loadArtwork
        self.deliverRequest = deliverRequest
        if self.deliverRequest == nil, self.canPost {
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
            self.postTask?.cancel()
            self.postTask = Task { await self.post(track) }
        }
        withObservationTracking {
            _ = (self.playerService.currentTrack, self.playerService.state, self.playerService.progress)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observe() }
        }
    }

    private func post(_ track: Song) async {
        guard self.canPost, self.settingsManager.showNowPlayingNotifications else { return }
        let artworkFile = await self.loadArtwork(track)
        defer {
            if let artworkFile {
                try? FileManager.default.removeItem(at: artworkFile)
            }
        }

        guard self.isCurrent(track) else { return }

        let content = UNMutableNotificationContent()
        content.title = track.title
        content.body = track.artistsDisplay.isEmpty ? String(localized: "Unknown Artist") : track.artistsDisplay
        content.sound = nil
        content.attachments = self.attachments(from: artworkFile)

        do {
            try await self.deliver(content, for: track)
        } catch {
            self.logger.error("Failed to post notification: \(error.localizedDescription)")
            guard !content.attachments.isEmpty, self.isCurrent(track) else { return }
            content.attachments = []
            do {
                try await self.deliver(content, for: track)
            } catch {
                self.logger.error("Failed to post notification: \(error.localizedDescription)")
            }
        }
    }

    private func attachments(from artworkFile: URL?) -> [UNNotificationAttachment] {
        guard let artworkFile else { return [] }
        do {
            return try [UNNotificationAttachment(identifier: "artwork", url: artworkFile)]
        } catch {
            self.logger.error("Failed to attach notification artwork: \(error.localizedDescription)")
            return []
        }
    }

    private func isCurrent(_ track: Song) -> Bool {
        guard !Task.isCancelled else { return false }
        guard self.playerService.currentTrack?.id == track.id, self.playerService.isPlaying else {
            if self.lastNotifiedTrackId == track.id {
                self.lastNotifiedTrackId = nil
            }
            return false
        }
        return self.settingsManager.showNowPlayingNotifications
    }

    private func deliver(_ content: UNNotificationContent, for track: Song) async throws {
        let request = UNNotificationRequest(identifier: "track-change-\(track.id)", content: content, trigger: nil)
        if let deliverRequest = self.deliverRequest {
            try await deliverRequest(request)
        } else {
            try await UNUserNotificationCenter.current().add(request)
        }
    }
}
