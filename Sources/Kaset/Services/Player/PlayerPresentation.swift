import Foundation

@MainActor
final class PlayerPresentation {
    enum MiniPlayerMode: Equatable {
        case auxiliary
        case switchFromMainWindow
    }

    enum MiniPlayerPanel: Equatable {
        case compact
        case expanded
        case lyrics
    }

    static let videoWindowGracePeriod: Duration = .seconds(3)

    private unowned let player: PlayerService
    private var restoreMainWindowRequested = false
    private var videoWindowOpenedAt: ContinuousClock.Instant?

    init(player: PlayerService) {
        self.player = player
    }

    func openMiniPlayer(mode: MiniPlayerMode = .auxiliary) {
        self.player.miniPlayerMode = mode
        self.player.isMiniPlayerVisible = true
        self.player.shouldRestoreMainWindowWhenMiniPlayerCloses = mode == .switchFromMainWindow
        self.restoreMainWindowRequested = false
    }

    @discardableResult
    func toggleMiniPlayer(mode: MiniPlayerMode = .auxiliary) -> Bool {
        guard self.player.isMiniPlayerVisible, self.player.miniPlayerMode == mode else {
            self.openMiniPlayer(mode: mode)
            return false
        }
        return self.closeMiniPlayer()
    }

    @discardableResult
    func closeMiniPlayer() -> Bool {
        self.closeMiniPlayer(restoringMainWindow: self.player.shouldRestoreMainWindowWhenMiniPlayerCloses)
    }

    @discardableResult
    func closeMiniPlayer(restoringMainWindow: Bool) -> Bool {
        self.player.isMiniPlayerVisible = false
        self.player.isMiniPlayerMiniaturized = false
        self.player.miniPlayerMode = .auxiliary
        self.player.shouldRestoreMainWindowWhenMiniPlayerCloses = false
        self.restoreMainWindowRequested = restoringMainWindow
        return restoringMainWindow
    }

    func consumeMiniPlayerMainWindowRestoreRequest() -> Bool {
        defer { self.restoreMainWindowRequested = false }
        return self.restoreMainWindowRequested
    }

    func toggleMiniPlayerPanel() {
        self.player.miniPlayerPanel = self.player.miniPlayerPanel == .expanded ? .compact : .expanded
    }

    func toggleQueueDisplayMode() {
        self.player.queueDisplayMode = self.player.queueDisplayMode == .popup ? .sidepanel : .popup
        self.player.session.savePreferences()
    }

    func requestArtistNavigation() {
        self.player.artistNavigationRequest = UUID()
    }

    func consumeArtistNavigationRequest(_ request: UUID) -> Bool {
        guard self.player.artistNavigationRequest == request else { return false }
        self.player.artistNavigationRequest = nil
        return true
    }

    func videoWindowDidOpen() {
        self.videoWindowOpenedAt = .now
    }

    func videoWindowDidClose() {
        self.videoWindowOpenedAt = nil
    }

    func trackDidChange() {
        let inGracePeriod = self.videoWindowOpenedAt.map { .now - $0 < Self.videoWindowGracePeriod } ?? false
        if self.player.showVideo, !inGracePeriod {
            self.player.showVideo = false
        }
    }

    func reset() {
        self.player.isMiniPlayerVisible = false
        self.player.showLyrics = false
        self.player.showQueue = false
        self.player.showVideo = false
        self.player.currentTrackHasVideo = false
    }
}
