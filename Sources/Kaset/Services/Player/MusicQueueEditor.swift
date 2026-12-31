import Foundation
import Observation

@MainActor
@Observable
final class MusicQueueEditor {
    struct OwnedItem {
        let item: MusicTransport.Item
        let progress: TimeInterval
        let duration: TimeInterval
    }

    struct Snapshot {
        enum Owner {
            case none
            case entry(UUID, progress: TimeInterval, duration: TimeInterval)
            case detached(Song, episode: ArtistEpisode?, progress: TimeInterval, duration: TimeInterval)
        }

        let queue: PlaybackQueue
        let shuffleMode: MusicShuffleMode
        let mix: MusicQueueLoader.Mix?
        let owner: Owner
        let resumes: Bool
        let ended: Bool
    }

    static let maxHistory = 10

    @ObservationIgnored private unowned let player: PlayerService
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    init(player: PlayerService) {
        self.player = player
    }

    var canUndo: Bool {
        !self.undoStack.isEmpty
    }

    var canRedo: Bool {
        !self.redoStack.isEmpty
    }

    func appendToQueue(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        self.commit { $0.append(songs.map { QueueEntry(song: $0) }) }
    }

    func insertNextInQueue(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        self.commit { $0.insertNext(songs.map { QueueEntry(song: $0) }) }
    }

    func removeFromQueue(entryIDs: Set<UUID>) {
        guard self.player.queueEntries.contains(where: { entryIDs.contains($0.id) }) else { return }
        self.commit { $0.remove { entryIDs.contains($0.id) } }
    }

    func reorderQueue(entryID: UUID, before targetID: UUID?) {
        guard entryID != self.player.queueEntryIDOwningCurrentPlayback,
              targetID.map({ self.player.playbackQueue.entry(id: $0) != nil }) ?? true
        else { return }
        var queue = self.player.playbackQueue
        guard queue.move(entryID, before: targetID) else { return }
        self.commit { $0 = queue }
    }

    func removeDuplicateQueueEntries() {
        guard self.player.queueHasDuplicateEntries else { return }
        let owner = self.player.queueEntryIDOwningCurrentPlayback
        self.commit { $0.removeDuplicates(preferring: owner) }
    }

    func shuffleQueue() {
        self.player.beginMusicPlaybackIntent()
        guard self.player.queueEntries.count > 1 else { return }
        self.commit { $0.shuffle(rememberingOrder: false) }
    }

    func clearQueue() {
        let player = self.player
        player.beginMusicPlaybackIntent()
        self.recordUndo()
        player.transport.clearBackStack()
        player.queueLoader.cancelPendingWork()
        player.renewQueueContext()
        let kept = player.currentTrack.map { QueueEntry(id: player.queueEntryIDOwningCurrentPlayback ?? UUID(), song: $0) }
        self.commit(recordingUndo: false) { $0 = PlaybackQueue(entries: kept.map { [$0] } ?? []) }
    }

    func stopAndClearQueue(intent: MusicPlaybackIntent) async {
        let player = self.player
        guard player.acceptsMusicPlaybackIntent(intent) else { return }
        let snapshot = self.snapshot()
        player.transport.stop()
        player.queueLoader.cancelPendingWork()
        player.renewQueueContext()
        self.push(snapshot)
        player.transport.clearBackStack()
        player.playbackQueue = PlaybackQueue()
        player.session.clearSaved()
    }

    func toggleShuffle() {
        self.player.beginMusicPlaybackIntent()
        self.setShuffleMode(self.player.shuffleEnabled ? .off : .on)
    }

    func cycleShuffleMode() {
        self.player.beginMusicPlaybackIntent()
        switch self.player.shuffleMode {
        case .off: self.setShuffleMode(.on)
        case .on: self.setShuffleMode(self.player.smartShuffleConfig().isEnabled ? .smart : .off)
        case .smart: self.setShuffleMode(.off)
        }
    }

    func cycleRepeatMode() {
        self.player.repeatMode = self.player.repeatMode.next
        self.player.session.savePreferences()
        self.player.webSync.syncInjection()
    }

    func setShuffleMode(_ mode: MusicShuffleMode) {
        let player = self.player
        let previous = player.shuffleMode
        guard mode != previous else { return }
        let owner = player.queueEntryIDOwningCurrentPlayback
        self.commit { queue in
            player.shuffleMode = mode
            queue.excludesSuggestions = false
            if previous == .smart {
                player.queueLoader.resetSmartShuffle()
                queue = queue.strippingSuggestions(keeping: owner)
            }
            if mode == .off {
                queue.unshuffle()
            } else {
                queue.shuffle(rememberingOrder: previous == .off)
            }
        }
        player.session.savePreferences()
        if mode == .smart {
            player.queueLoader.scheduleSmartFill()
        }
    }

    func undoQueue(intent: MusicPlaybackIntent) async {
        guard self.player.acceptsMusicPlaybackIntent(intent), let snapshot = self.undoStack.popLast() else { return }
        self.redoStack.append(self.snapshot())
        self.restore(snapshot)
    }

    func redoQueue(intent: MusicPlaybackIntent) async {
        guard self.player.acceptsMusicPlaybackIntent(intent), let snapshot = self.redoStack.popLast() else { return }
        self.undoStack.append(self.snapshot())
        self.restore(snapshot)
    }

    func clearHistory() {
        self.undoStack.removeAll()
        self.redoStack.removeAll()
    }

    func recordUndo() {
        self.push(self.snapshot())
    }

    func commit(recordingUndo: Bool = true, _ change: (inout PlaybackQueue) -> Void) {
        if recordingUndo {
            self.recordUndo()
            self.player.transport.clearBackStack()
        }
        change(&self.player.playbackQueue)
        self.didMutate()
    }

    func didMutate() {
        self.player.webSync.syncInjection()
        self.player.enricher.queueDidChange()
        self.player.session.saveSoon()
    }

    private func push(_ snapshot: Snapshot) {
        self.undoStack.append(snapshot)
        if self.undoStack.count > Self.maxHistory {
            self.undoStack.removeFirst()
        }
        self.redoStack.removeAll()
    }

    private func snapshot() -> Snapshot {
        let player = self.player
        var queue = player.playbackQueue
        queue.mapSongs(QueueSongMetadata.strippingAccountMetadata)
        let owner: Snapshot.Owner = if let id = player.queueEntryIDOwningCurrentPlayback {
            .entry(id, progress: player.progress, duration: player.duration)
        } else if let track = player.currentTrack {
            .detached(
                QueueSongMetadata.strippingAccountMetadata(track), episode: player.currentEpisode,
                progress: player.progress, duration: player.duration
            )
        } else {
            .none
        }
        return Snapshot(
            queue: queue, shuffleMode: player.shuffleMode, mix: player.queueLoader.mix, owner: owner,
            resumes: player.binding.wantsPlayback, ended: player.state == .ended
        )
    }

    private func restore(_ snapshot: Snapshot) {
        let player = self.player
        player.queueLoader.cancelPendingWork()
        player.renewQueueContext()
        player.transport.clearBackStack()
        let downgrades = snapshot.shuffleMode == .smart && !player.smartShuffleConfig().isEnabled
        let owned = self.ownedItem(for: snapshot.owner, in: snapshot.queue)
        player.playbackQueue = downgrades ? snapshot.queue.strippingSuggestions(keeping: owned?.item.entryID) : snapshot.queue
        player.shuffleMode = downgrades ? .on : snapshot.shuffleMode
        player.queueLoader.mix = snapshot.mix
        player.session.savePreferences()
        if let owned {
            if snapshot.ended {
                player.transport.present(owned.item, progress: owned.progress, duration: owned.duration, ended: true)
            } else {
                let startAt = owned.item.episode?.isLive == true ? nil : owned.progress
                player.transport.start(owned.item, at: startAt, playing: snapshot.resumes)
            }
        } else {
            player.transport.stop()
        }
        self.didMutate()
        if player.shuffleMode == .smart {
            player.queueLoader.scheduleSmartFill()
        }
    }

    private func ownedItem(for owner: Snapshot.Owner, in queue: PlaybackQueue) -> OwnedItem? {
        switch owner {
        case .none:
            return nil
        case let .entry(id, progress, duration):
            guard let entry = queue.entry(id: id) else { return nil }
            return OwnedItem(item: MusicTransport.Item(song: entry.song, entryID: id, episode: nil), progress: progress, duration: duration)
        case let .detached(song, episode, progress, duration):
            return OwnedItem(item: MusicTransport.Item(song: song, entryID: nil, episode: episode), progress: progress, duration: duration)
        }
    }
}
