import Foundation
import Observation
import UserNotifications

@MainActor
final class NotificationService {
    private let playerService: PlayerService
    private let settingsManager: SettingsManager
    private let logger = DiagnosticsLogger.notification
    private(set) var lastNotifiedTrackId: String?

    private var canPost: Bool {
        Bundle.main.bundleIdentifier != nil && !UITestConfig.isRunningUnitTests
    }

    init(playerService: PlayerService, settingsManager: SettingsManager = .shared) {
        self.playerService = playerService
        self.settingsManager = settingsManager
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
        let content = UNMutableNotificationContent()
        content.title = track.title
        content.body = track.artistsDisplay.isEmpty ? "Unknown Artist" : track.artistsDisplay
        content.sound = nil
        let request = UNNotificationRequest(identifier: "track-change-\(track.id)", content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            self.logger.error("Failed to post notification: \(error.localizedDescription)")
        }
    }
}
