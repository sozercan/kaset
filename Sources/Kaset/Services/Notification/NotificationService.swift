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
    private static let loadingResolutionCheckInterval: Duration = .milliseconds(10)
    private static let loadingResolutionMaxChecks = 50
    private var isObservationActive = false
    private var observationGeneration = 0
    private var latestNotificationAttempt = 0
    private var loadingResolutionTask: Task<Void, Never>?
    private var pendingLoadingTrackId: String?
    private var previousObservedTrackId: String?
    private var previousObservedIsPlaying = false
    private(set) var lastNotifiedTrackId: String?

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
        self.requestAuthorization()
        self.startObserving()
    }

    private func requestAuthorization() {
        guard Bundle.main.bundleIdentifier != nil, !UITestConfig.isRunningUnitTests else { return }
        Task {
            do {
                let granted = try await UNUserNotificationCenter.current()
                    .requestAuthorization(options: [.alert])
                self.logger.info("Notification authorization: \(granted)")
            } catch {
                self.logger.error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func startObserving() {
        guard !self.isObservationActive else { return }

        self.isObservationActive = true
        self.observationGeneration += 1
        let generation = self.observationGeneration

        self.previousObservedTrackId = nil
        self.previousObservedIsPlaying = self.playerService.isPlaying
        let initialTrackToNotify = self.notificationCandidateForCurrentState()

        self.registerPlayerObservation(generation: generation)

        guard let initialTrackToNotify else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isObserving(generation: generation) else { return }
            await self.postTrackNotification(initialTrackToNotify)
        }
    }

    private func registerPlayerObservation(generation: Int) {
        guard self.isObserving(generation: generation) else { return }

        let playerService = self.playerService
        withObservationTracking {
            _ = playerService.currentTrack
            _ = playerService.currentTrack?.id
            _ = playerService.currentTrack?.title
            _ = playerService.state
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                await self?.handlePlayerObservationChanged(generation: generation)
            }
        }
    }

    private func handlePlayerObservationChanged(generation: Int) async {
        guard self.isObserving(generation: generation) else { return }

        let trackToNotify = self.notificationCandidateForCurrentState()

        self.registerPlayerObservation(generation: generation)

        guard let trackToNotify, self.isObserving(generation: generation) else { return }
        await self.postTrackNotification(trackToNotify)
    }

    private func notificationCandidateForCurrentState() -> Song? {
        let currentTrack = self.playerService.currentTrack
        let isPlaying = self.playerService.isPlaying

        defer {
            if currentTrack == nil {
                self.previousObservedTrackId = nil
            } else if currentTrack?.title != "Loading..." {
                self.previousObservedTrackId = currentTrack?.id
            }
            self.previousObservedIsPlaying = isPlaying
        }

        guard let track = currentTrack else { return nil }

        if track.title == "Loading..." {
            if isPlaying, track.id != self.lastNotifiedTrackId {
                self.scheduleLoadingResolutionCheck(for: track.id)
            }
            return nil
        }

        guard track.id != self.lastNotifiedTrackId else { return nil }

        let trackChanged = track.id != self.previousObservedTrackId
        let playbackJustStarted = isPlaying && !self.previousObservedIsPlaying

        guard isPlaying, trackChanged || playbackJustStarted else { return nil }

        self.clearLoadingResolutionCheck()
        self.lastNotifiedTrackId = track.id
        return track
    }

    private func scheduleLoadingResolutionCheck(for trackId: String) {
        guard self.pendingLoadingTrackId != trackId else { return }

        self.loadingResolutionTask?.cancel()
        self.pendingLoadingTrackId = trackId
        let generation = self.observationGeneration

        self.loadingResolutionTask = Task { @MainActor [weak self] in
            guard let self else { return }

            for _ in 0 ..< Self.loadingResolutionMaxChecks {
                guard self.isObserving(generation: generation), !Task.isCancelled else { return }

                await Task.yield()
                if let trackToNotify = self.loadingResolutionNotificationCandidate(for: trackId) ?? self.notificationCandidateForCurrentState(),
                   self.isObserving(generation: generation)
                {
                    await self.postTrackNotification(trackToNotify)
                    return
                }

                guard self.playerService.currentTrack?.id == trackId,
                      self.playerService.currentTrack?.title == "Loading..."
                else {
                    self.clearLoadingResolutionCheck()
                    return
                }

                do {
                    try await Task.sleep(for: Self.loadingResolutionCheckInterval)
                } catch {
                    return
                }
            }

            self.clearLoadingResolutionCheck()
        }
    }

    private func loadingResolutionNotificationCandidate(for trackId: String) -> Song? {
        guard let track = self.playerService.currentTrack,
              track.id == trackId,
              track.title != "Loading...",
              self.playerService.isPlaying,
              track.id != self.lastNotifiedTrackId
        else { return nil }

        self.previousObservedTrackId = track.id
        self.previousObservedIsPlaying = true
        self.clearLoadingResolutionCheck()
        self.lastNotifiedTrackId = track.id
        return track
    }

    private func clearLoadingResolutionCheck() {
        self.pendingLoadingTrackId = nil
        self.loadingResolutionTask = nil
    }

    private func isObserving(generation: Int) -> Bool {
        self.isObservationActive && self.observationGeneration == generation
    }

    var isObserving: Bool {
        self.isObservationActive
    }

    func stopObserving() {
        guard self.isObservationActive else { return }

        self.isObservationActive = false
        self.observationGeneration += 1
        self.loadingResolutionTask?.cancel()
        self.clearLoadingResolutionCheck()
    }

    private func forgetDiscardedTrack(_ trackId: String) {
        if self.lastNotifiedTrackId == trackId {
            self.lastNotifiedTrackId = nil
        }
        if self.previousObservedTrackId == trackId {
            self.previousObservedTrackId = nil
        }
    }

    private func postTrackNotification(_ track: Song) async {
        guard self.deliverRequest != nil || (Bundle.main.bundleIdentifier != nil && !UITestConfig.isRunningUnitTests)
        else { return }
        guard self.settingsManager.showNowPlayingNotifications else {
            self.logger.debug("Notifications disabled in settings, skipping: \(track.title)")
            return
        }

        let content = UNMutableNotificationContent()
        content.title = track.title
        content.body = track.artistsDisplay.isEmpty ? "Unknown Artist" : track.artistsDisplay
        content.sound = nil

        let generation = self.observationGeneration
        self.latestNotificationAttempt += 1
        let attempt = self.latestNotificationAttempt
        let artworkFile = await self.loadArtwork(track)
        defer {
            if let artworkFile {
                try? FileManager.default.removeItem(at: artworkFile)
            }
        }

        guard self.isObserving(generation: generation),
              self.latestNotificationAttempt == attempt
        else { return }

        guard self.playerService.currentTrack?.id == track.id else {
            self.forgetDiscardedTrack(track.id)
            return
        }

        guard self.settingsManager.showNowPlayingNotifications else { return }

        if let artworkFile {
            do {
                content.attachments = try [UNNotificationAttachment(identifier: "artwork", url: artworkFile)]
            } catch {
                self.logger.error("Failed to attach notification artwork: \(error.localizedDescription)")
            }
        }

        let request = UNNotificationRequest(
            identifier: "track-change-\(track.id)",
            content: content,
            trigger: nil
        )

        do {
            if let deliverRequest = self.deliverRequest {
                try await deliverRequest(request)
            } else {
                try await UNUserNotificationCenter.current().add(request)
            }
            self.logger.debug("Posted notification for: \(track.title)")
        } catch {
            self.logger.error("Failed to post notification: \(error.localizedDescription)")
        }
    }
}
