import Foundation
import Observation

@MainActor
@Observable
final class PlaybackSessionStore {
    private enum Key {
        static let queue = "kaset.saved.queue"
        static let queueIndex = "kaset.saved.queueIndex"
        static let session = "kaset.saved.playbackSession"
        static let volume = "playerVolume"
        static let volumeBeforeMute = "playerVolumeBeforeMute"
        static let shuffleEnabled = "playerShuffleEnabled"
        static let shuffleMode = "playerShuffleMode"
        static let repeatMode = "playerRepeatMode"
        static let queueDisplayMode = "kaset.queue.displayMode"
    }

    var preservesSavedSessionWhileDisabled = false
    var encodeInBackground: (PersistedPlaybackSession) async -> PersistedPlaybackSession.Encoded? = { await $0.encodedInBackground() }
    private(set) var owner: QueueOwner?
    private(set) var hasResolvedStartupOwnership = false
    private(set) var writeCount = 0
    private var keySuffix = ""
    private var suppressNextEmptyPersistence = false
    private var recoveringAsGuest = false
    private var lastSavedSignature: Data?
    private var pendingSave: Task<Void, Never>?
    private unowned let player: PlayerService

    init(player: PlayerService) {
        self.player = player
    }

    private var defaults: UserDefaults {
        self.player.queuePersistenceDefaults
    }

    private var preservesRestoredOwnership: Bool {
        self.player.isPendingRestoredLoadDeferred && !self.hasResolvedStartupOwnership
    }

    func useNamespaceForTesting(_ namespace: String) {
        self.keySuffix = namespace.isEmpty ? "" : ".\(namespace)"
    }

    func save(owner override: QueueOwner? = nil) {
        self.pendingSave?.cancel()
        guard let session = self.snapshot(owner: override), let encoded = session.encoded() else { return }
        self.write(session, encoded)
    }

    func saveSoon() {
        self.pendingSave?.cancel()
        guard let session = self.snapshot(owner: nil) else { return }
        self.pendingSave = Task { [player = self.player, encode = self.encodeInBackground] in
            guard let encoded = await encode(session), !Task.isCancelled else { return }
            player.session.write(session, encoded)
        }
    }

    func waitForPendingSave() async {
        while let task = self.pendingSave {
            await task.value
            if self.pendingSave == task {
                return
            }
        }
    }

    private func snapshot(owner override: QueueOwner?) -> PersistedPlaybackSession? {
        let player = self.player
        guard !player.playbackQueue.isEmpty || player.currentTrack != nil else {
            self.handleEmptyQueue()
            return nil
        }
        self.suppressNextEmptyPersistence = false
        self.preservesSavedSessionWhileDisabled = false
        let (queue, currentID) = self.persistableQueue()
        guard !queue.isEmpty else {
            self.clearSaved()
            return nil
        }
        let owner = self.preservesRestoredOwnership ? self.owner ?? .signedIn : override ?? self.playbackOwner
        let duration = player.duration > 0 ? player.duration : player.currentTrack?.duration ?? 0
        self.owner = owner
        return PersistedPlaybackSession(
            queue: queue, currentID: currentID, clock: (player.progress, duration),
            currentVideoId: player.currentTrack?.videoId, owner: owner, shuffleMode: player.shuffleMode
        )
    }

    private func write(_ session: PersistedPlaybackSession, _ encoded: PersistedPlaybackSession.Encoded) {
        guard encoded.session != self.lastSavedSignature || self.defaults.data(forKey: self.key(Key.session)) == nil else { return }
        self.defaults.set(encoded.queue, forKey: self.key(Key.queue))
        self.defaults.set(session.currentIndex, forKey: self.key(Key.queueIndex))
        self.defaults.set(encoded.session, forKey: self.key(Key.session))
        self.lastSavedSignature = encoded.session
        self.writeCount += 1
    }

    @discardableResult
    func restore() -> Bool {
        if let data = self.defaults.data(forKey: self.key(Key.session)) {
            if let session = try? JSONDecoder().decode(PersistedPlaybackSession.self, from: data), let queue = session.restoredQueue() {
                self.owner = session.owner
                self.apply(queue, progress: session.progress, duration: session.duration)
                let mode = session.shuffleMode ?? self.player.shuffleMode
                self.player.shuffleMode = SmartShuffle.resolvedMode(mode, smartShuffleEnabled: self.player.smartShuffleConfig().isEnabled)
                self.scheduleSmartFillIfNeeded()
                return true
            }
            self.defaults.removeObject(forKey: self.key(Key.session))
        }
        return self.restoreLegacy()
    }

    func loadOwnerScopeWithoutRestoring() {
        self.preservesSavedSessionWhileDisabled = true
        let session = self.defaults.data(forKey: self.key(Key.session))
            .flatMap { try? JSONDecoder().decode(PersistedPlaybackSession.self, from: $0) }
        self.owner = session?.queue.isEmpty == false ? session?.owner : nil
    }

    func clearSaved() {
        self.pendingSave?.cancel()
        [Key.queue, Key.queueIndex, Key.session].forEach { self.defaults.removeObject(forKey: self.key($0)) }
        self.lastSavedSignature = nil
    }

    func clearPlaybackForGuestStartup() {
        self.hasResolvedStartupOwnership = true
        guard self.owner != .guest else { return }
        self.clearForBoundary()
    }

    func clearGuestPlaybackForAuthenticatedStartup() {
        self.hasResolvedStartupOwnership = true
        guard self.owner == .guest else { return }
        self.clearForBoundary()
    }

    func clearPlaybackForSignOut() {
        self.hasResolvedStartupOwnership = true
        self.preservesSavedSessionWhileDisabled = false
        self.suppressNextEmptyPersistence = false
        self.owner = nil
        self.clearForPrivacyBoundary(persistEmptyQueue: true)
    }

    func tearDownForExperienceChange() {
        if !self.player.hasNoLoadedMusicPlayback || !self.player.playbackQueue.isEmpty {
            self.save()
        }
        self.preservesSavedSessionWhileDisabled = true
        self.clearForPrivacyBoundary(persistEmptyQueue: false)
    }

    func resumeAfterExperienceChange() {
        guard self.preservesSavedSessionWhileDisabled else { return }
        self.preservesSavedSessionWhileDisabled = false
        if self.player.playbackQueue.isEmpty, self.player.currentTrack == nil {
            self.restore()
        }
    }

    var usesCookieFreeDataStore: Bool {
        self.recoveringAsGuest || self.player.authService?.shouldUseCookieFreePlaybackDataStore == true
    }

    func reloadCurrentTrackForAuthDataStoreChange(confirmingProfile: Bool = false) {
        self.recoveringAsGuest = self.player.authService?.loginCleanupRequired == true
        self.player.webPlayer.rebuildForAuthDataStoreChange(usesCookieFreeDataStore: self.usesCookieFreeDataStore)
        guard self.player.currentTrack != nil else { return }
        self.reloadCurrentTrack(confirmingProfile: confirmingProfile)
    }

    func reloadCurrentTrackForIdentitySwitch(confirmingProfile: Bool = false) {
        if self.recoveringAsGuest {
            self.recoveringAsGuest = false
            self.player.webPlayer.rebuildForAuthDataStoreChange(usesCookieFreeDataStore: self.usesCookieFreeDataStore)
        }
        self.reloadCurrentTrack(confirmingProfile: confirmingProfile)
    }

    private func reloadCurrentTrack(confirmingProfile: Bool) {
        guard SettingsManager.shared.appExperience.includesMusic else { return }
        let player = self.player
        player.library.resetAccountSession(clearsLikes: false)
        if !confirmingProfile {
            self.invalidateQueueWork()
        } else if player.transport.playNextIntent != player.currentMusicPlaybackIntent {
            player.beginMusicPlaybackIntent(issuedAt: player.musicPlaybackIntentIssuedAt)
            let mix = player.queueLoader.mix
            self.resetQueueContext()
            player.queueLoader.mix = mix
        }
        player.playbackQueue.mapSongs(QueueSongMetadata.strippingAccountMetadata)
        player.currentTrack = player.currentTrack.map(QueueSongMetadata.strippingAccountMetadata)
        player.library.trackDidChange(player.currentTrack)
        self.save()
        self.reloadBoundTrack()
    }

    func invalidateQueueWork() {
        self.player.beginMusicPlaybackIntent(issuedAt: Date().timeIntervalSince1970 * 1000)
        self.resetQueueContext()
    }

    func discardAccountAudio() {
        let auth = self.player.authService
        let allowPlayback = auth?.hasPersonalAccount == true || auth?.needsReauth == true
        if allowPlayback, self.recoveringAsGuest, self.player.nativeAudio == nil {
            return
        }
        self.recoveringAsGuest = allowPlayback
        if let audio = self.player.nativeAudio {
            guard !audio.low else { return }
            if audio.canKeepGuestStream {
                audio.discardAccountPrefetch(restart: allowPlayback || auth?.isGuestModeEnabled == true)
                return
            }
        } else {
            guard allowPlayback else { return }
            self.player.webPlayer.rebuildForAuthDataStoreChange(usesCookieFreeDataStore: true)
        }
        self.reloadBoundTrack(allowPlayback: allowPlayback)
    }

    private func reloadBoundTrack(allowPlayback: Bool = true) {
        let player = self.player
        guard let load = player.binding.load else { return }
        let playing = allowPlayback && load.wantsPlayback
        let handoff = allowPlayback ? player.nativeAudio?.gaplessHandoff : nil
        player.transport.stopNativeAudio()
        if let (entry, position) = handoff {
            player.transport.adopt(entry, playing ? .resume(at: position) : .paused(at: position))
            return
        }
        let position = player.state == .ended ? 0 : player.progress
        if playing {
            player.transport.reload(at: position, playing: true)
        } else {
            player.binding = .deferred(resumeAt: position)
            if player.state != .ended {
                player.state = .paused
            }
        }
    }

    func loadPreferences() {
        let player = self.player
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Key.volume) != nil {
            player.volume = min(1, max(0, defaults.double(forKey: Key.volume)))
        }
        let beforeMute = defaults.object(forKey: Key.volumeBeforeMute) != nil ? defaults.double(forKey: Key.volumeBeforeMute) : player.volume
        player.volumeBeforeMute = beforeMute > 0 ? beforeMute : 1
        player.queueDisplayMode = defaults.string(forKey: Key.queueDisplayMode).flatMap(QueueDisplayMode.init) ?? .popup
        guard SettingsManager.shared.rememberPlaybackSettings else { return }
        let legacyShuffle: MusicShuffleMode? = defaults.object(forKey: Key.shuffleEnabled) == nil ? nil : defaults.bool(forKey: Key.shuffleEnabled) ? .on : .off
        let mode = defaults.string(forKey: Key.shuffleMode).flatMap(MusicShuffleMode.init) ?? legacyShuffle ?? .off
        player.shuffleMode = SmartShuffle.resolvedMode(mode, smartShuffleEnabled: player.smartShuffleConfig().isEnabled)
        player.repeatMode = defaults.string(forKey: Key.repeatMode).flatMap(MusicRepeatMode.init) ?? .off
    }

    func savePreferences() {
        let player = self.player
        let defaults = UserDefaults.standard
        defaults.set(player.volume, forKey: Key.volume)
        defaults.set(player.volumeBeforeMute, forKey: Key.volumeBeforeMute)
        defaults.set(player.queueDisplayMode.rawValue, forKey: Key.queueDisplayMode)
        guard SettingsManager.shared.rememberPlaybackSettings else { return }
        defaults.set(player.shuffleMode.rawValue, forKey: Key.shuffleMode)
        defaults.set(player.shuffleEnabled, forKey: Key.shuffleEnabled)
        defaults.set(player.repeatMode.rawValue, forKey: Key.repeatMode)
    }
}

extension PlaybackSessionStore {
    func claim(for ownerID: String?) -> Bool {
        if case let .user(previous) = self.owner, previous != ownerID {
            self.clearPlaybackForSignOut()
            self.owner = ownerID.map(QueueOwner.user)
            return false
        }
        if let ownerID, self.owner != .guest, self.owner != .user(ownerID) {
            self.owner = .user(ownerID)
            if self.player.currentTrack != nil {
                self.saveSoon()
            }
        }
        return true
    }

    func loginEnded() {
        guard self.owner == .signedIn || self.owner == nil else { return }
        let auth = self.player.authService
        self.owner = auth?.needsReauth == true || auth?.hasPersonalAccount == true ? .user(UUID().uuidString) : nil
    }
}

private extension PlaybackSessionStore {
    func key(_ base: String) -> String {
        base + self.keySuffix
    }

    var playbackOwner: QueueOwner {
        let auth = self.player.authService
        guard auth?.shouldPersistGuestPlaybackState != true else { return .guest }
        guard let owner = self.owner, owner != .guest else {
            return auth?.principal.channel?.ownerID.map(QueueOwner.user) ?? .signedIn
        }
        return owner
    }

    func persistableQueue() -> (PlaybackQueue, UUID?) {
        let player = self.player
        if let owner = player.queueEntryIDOwningCurrentPlayback {
            return (player.playbackQueue.strippingSuggestions(keeping: owner), owner)
        }
        if let track = player.currentTrack {
            let entry = QueueEntry(song: track)
            return (PlaybackQueue(entries: [entry]), entry.id)
        }
        return (player.playbackQueue.strippingSuggestions(keeping: nil), nil)
    }

    func handleEmptyQueue() {
        guard !self.preservesSavedSessionWhileDisabled else { return }
        guard !self.suppressNextEmptyPersistence else {
            self.suppressNextEmptyPersistence = false
            return
        }
        self.clearSaved()
    }

    func restoreLegacy() -> Bool {
        guard let data = self.defaults.data(forKey: self.key(Key.queue)),
              let index = self.defaults.object(forKey: self.key(Key.queueIndex)) as? Int
        else { return false }
        guard let songs = try? JSONDecoder().decode([Song].self, from: data), !songs.isEmpty else {
            self.clearSaved()
            return false
        }
        let queue = PlaybackQueue(songs: songs, currentIndex: index)
        self.owner = nil
        self.apply(queue, progress: 0, duration: queue.current?.song.duration ?? 0)
        self.scheduleSmartFillIfNeeded()
        return true
    }

    func apply(_ queue: PlaybackQueue, progress: TimeInterval, duration: TimeInterval) {
        guard let entry = queue.current else { return }
        self.player.beginMusicPlaybackIntent()
        self.resetQueueContext()
        self.player.playbackQueue = queue
        if let persisted = entry.song.likeStatus, persisted != .indifferent {
            self.player.songLikeStatusManager.setStatus(persisted, for: entry.song.videoId)
        }
        let item = MusicTransport.Item(song: entry.song, entryID: entry.id, episode: nil)
        self.player.transport.present(item, progress: progress, duration: duration, ended: false)
    }

    func scheduleSmartFillIfNeeded() {
        if self.player.shuffleMode == .smart {
            self.player.queueLoader.scheduleSmartFill()
        }
    }

    func resetQueueContext() {
        self.player.queueLoader.cancelPendingWork()
        self.player.renewQueueContext()
        self.player.transport.clearBackStack()
        self.player.queueEditor.clearHistory()
    }

    func clearForBoundary() {
        self.preservesSavedSessionWhileDisabled = false
        self.suppressNextEmptyPersistence = false
        self.owner = nil
        self.clearSaved()
        self.clearForPrivacyBoundary(persistEmptyQueue: true)
    }

    func clearForPrivacyBoundary(persistEmptyQueue: Bool) {
        let player = self.player
        player.library.resetAccountSession(clearsLikes: true)
        player.transport.stop()
        player.webPlayer.tearDown()
        self.resetQueueContext()
        player.presentation.reset()
        player.playbackStateVideoId = nil
        self.suppressNextEmptyPersistence = !persistEmptyQueue
        player.playbackQueue = PlaybackQueue()
        if persistEmptyQueue {
            self.save()
        }
    }
}
