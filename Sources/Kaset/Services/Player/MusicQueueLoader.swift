import Foundation
import Observation

@MainActor
@Observable
final class MusicQueueLoader {
    struct Mix: Equatable {
        let token: String
        let requiresAuth: Bool
    }

    struct InstalledQueue {
        let intent: MusicPlaybackIntent
        let context: UUID
        let isDeferred: Bool
    }

    private(set) var isApplyingSmartShuffle = false
    @ObservationIgnored var mix: Mix?
    private(set) var isQueueLoading = false
    private var pendingAdvance: (source: UUID, intent: MusicPlaybackIntent)?
    private var retryPage: (@MainActor (PlayerService) async -> Void)?
    @ObservationIgnored private unowned let player: PlayerService
    @ObservationIgnored private var mixTask: Task<Bool, Never>?
    @ObservationIgnored private var smartTask: Task<Void, Never>?
    @ObservationIgnored private var seenSuggestions: Set<String> = []
    @ObservationIgnored private var exhaustedSeeds: Set<String> = []

    init(player: PlayerService) {
        self.player = player
    }

    func cancelPendingWork() {
        self.mixTask?.cancel()
        self.mixTask = nil
        self.mix = nil
        self.isQueueLoading = false
        self.retryPage = nil
        self.cancelPendingAdvance()
        self.resetSmartShuffle()
    }

    func cancelPendingAdvance() {
        self.pendingAdvance = nil
    }

    func endQueue(continuingWhenSongsArrive continues: Bool) {
        let source = self.player.queueEntryIDOwningCurrentPlayback
        let hadEnded = self.player.state == .ended
        self.player.transport.markEnded()
        guard continues || !hadEnded else { return }
        self.pendingAdvance = continues && (self.isQueueLoading || self.canRetry) ? source.map { ($0, self.player.currentMusicPlaybackIntent) } : nil
    }

    var waitingForSongs: Bool {
        guard self.isQueueLoading, let pendingAdvance else { return false }
        return self.player.state == .ended && !self.player.binding.wantsPlayback
            && self.player.playingEntryID == pendingAdvance.source && self.player.acceptsMusicPlaybackIntent(pendingAdvance.intent)
    }

    var canRetry: Bool {
        self.retryPage != nil
    }

    func failedToLoadPage(_ token: UUID, retry: @escaping @MainActor (PlayerService) async -> Void) {
        guard self.isCurrentQueueLoad(token), self.isQueueLoading else { return }
        self.isQueueLoading = false
        self.retryPage = retry
        self.player.queueEditor.didMutate()
    }

    func retryLoading() async {
        guard let retryPage else { return }
        self.retryPage = nil
        self.isQueueLoading = true
        await retryPage(self.player)
    }

    func resetSmartShuffle() {
        self.smartTask?.cancel()
        self.smartTask = nil
        self.isApplyingSmartShuffle = false
        self.seenSuggestions = []
        self.exhaustedSeeds = []
    }

    func playQueue(_ songs: [Song], startingAt index: Int, deferringSmartShuffleFill: Bool, intent: MusicPlaybackIntent) async -> UUID? {
        guard let installed = self.installQueue(songs, startingAt: index, deferringSmartShuffleFill: deferringSmartShuffleFill, intent: intent)
        else { return nil }
        return await self.startInstalledQueue(installed)
    }

    func installQueue(_ songs: [Song], startingAt index: Int, deferringSmartShuffleFill: Bool, intent: MusicPlaybackIntent) -> InstalledQueue? {
        guard self.player.acceptsMusicPlaybackIntent(intent), !songs.isEmpty else { return nil }
        var queue = PlaybackQueue(songs: songs, currentIndex: index)
        if self.player.shuffleEnabled {
            queue.shuffle(rememberingOrder: true)
        }
        self.beginContext(queue)
        self.isQueueLoading = deferringSmartShuffleFill
        return InstalledQueue(intent: intent, context: self.player.queueContext, isDeferred: deferringSmartShuffleFill)
    }

    @discardableResult
    func startInstalledQueue(_ installed: InstalledQueue) async -> UUID? {
        let token = installed.isDeferred ? installed.context : nil
        guard self.player.acceptsMusicPlaybackIntent(installed.intent) else { return token }
        self.startCurrentEntry()
        if self.player.shuffleMode == .smart, !installed.isDeferred {
            await self.fillSmartWindow()
        }
        return token
    }

    func isCurrentQueueLoad(_ token: UUID) -> Bool {
        token == self.player.queueContext
    }

    func appendOriginalTracks(_ songs: [Song], shuffleAdditions: Bool = false) {
        guard !songs.isEmpty else { return }
        let entries = songs.map { QueueEntry(song: $0) }
        if case let .shuffled(original) = self.player.playbackQueue.order {
            self.player.playbackQueue.order = .shuffled(original: original + entries)
        } else if self.player.shuffleEnabled {
            self.player.playbackQueue.order = .shuffled(original: self.player.queueEntries + entries)
        }
        self.player.playbackQueue.append(shuffleAdditions ? entries.shuffled() : entries)
        self.player.nativeAudio?.prepareNext()
        if !self.isQueueLoading {
            self.player.session.saveSoon()
        }
        self.continueEndedQueue()
    }

    func endQueueLoading(_ token: UUID, reshuffling: Bool = true) async {
        guard self.isCurrentQueueLoad(token), self.isQueueLoading else { return }
        self.isQueueLoading = false
        self.cancelPendingAdvance()
        self.resetSmartShuffle()
        let owner = self.player.queueEntryIDOwningCurrentPlayback
        self.player.queueEditor.commit(recordingUndo: false) { queue in
            queue = queue.strippingSuggestions(keeping: owner)
            if reshuffling, self.player.shuffleEnabled {
                queue.shuffle(rememberingOrder: false)
            }
        }
        await self.fillSmartWindow()
    }

    func playWithRadio(song: Song, intent: MusicPlaybackIntent) async {
        guard self.player.acceptsMusicPlaybackIntent(intent) else { return }
        let seed = QueueEntry(song: song)
        self.beginContext(PlaybackQueue(entries: [seed]))
        self.startCurrentEntry()
        let context = self.player.queueContext
        let related = await self.fetchRadio(song.videoId, excluding: [])
        guard !related.isEmpty, context == self.player.queueContext,
              self.player.queueEntryIDOwningCurrentPlayback == seed.id
        else { return }
        self.player.queueEditor.commit(recordingUndo: false) { queue in
            queue.append(related)
            if self.player.shuffleEnabled {
                queue.shuffle(rememberingOrder: true)
            }
        }
    }

    func loadRadio(seed: Song, intent: MusicPlaybackIntent) async -> Bool {
        let context = self.player.queueContext
        let related = await self.fetchRadio(seed.videoId, excluding: [])
        guard !related.isEmpty, context == self.player.queueContext,
              self.player.acceptsMusicPlaybackIntent(intent), self.player.currentTrack?.videoId == seed.videoId,
              self.player.playbackQueue.isEmpty
        else { return false }
        let seedEntry = QueueEntry(song: seed)
        self.player.queueEditor.commit { queue in
            queue = PlaybackQueue(entries: [seedEntry] + related)
            if self.player.shuffleEnabled {
                queue.shuffle(rememberingOrder: true)
            }
        }
        self.player.playingEntryID = seedEntry.id
        return true
    }

    func startRadio(song: Song, queueEntryID: UUID?, intent: MusicPlaybackIntent) async {
        let player = self.player
        guard let owner = player.queueEntryIDOwningCurrentPlayback, player.currentTrack?.videoId == song.videoId,
              queueEntryID == nil || queueEntryID == owner
        else {
            await self.playWithRadio(song: song, intent: intent)
            return
        }
        guard player.acceptsMusicPlaybackIntent(intent) else { return }
        let wasEnded = player.state == .ended
        if player.state == .paused {
            player.transport.resume()
        }
        let context = player.queueContext
        let upToOwner = player.queueEntries.prefix { $0.id != owner }.map(\.song.videoId)
        let related = await self.fetchRadio(song.videoId, excluding: Set(upToOwner))
        guard !related.isEmpty, context == player.queueContext, player.queueEntryIDOwningCurrentPlayback == owner,
              let ownerIndex = player.playbackQueue.index(of: owner)
        else { return }
        let keptEntries = Array(player.queueEntries[...ownerIndex])
        let natural = PlaybackQueue(entries: keptEntries, order: player.playbackQueue.order).naturalOrder
        let queue = player.shuffleEnabled
            ? PlaybackQueue(entries: keptEntries + related.shuffled(), currentIndex: ownerIndex, order: .shuffled(original: natural + related))
            : PlaybackQueue(entries: keptEntries + related, currentIndex: ownerIndex)
        self.beginContext(queue)
        player.queueEditor.didMutate()
        if wasEnded, let next = queue.entries[safe: ownerIndex + 1] {
            await player.transport.playEntry(next.id, intent: intent)
        } else {
            await self.fillSmartWindow()
        }
    }

    func playWithMix(playlistId: String, startVideoId: String?, intent: MusicPlaybackIntent) async {
        guard self.player.acceptsMusicPlaybackIntent(intent), let client = self.player.ytMusicClient,
              let result = try? await client.getMixQueue(playlistId: playlistId, startVideoId: startVideoId),
              !result.songs.isEmpty, self.player.acceptsMusicPlaybackIntent(intent)
        else { return }
        self.beginContext(PlaybackQueue(songs: result.songs.shuffled()))
        let requiresAuth = self.player.authService?.hasPersonalAccount == true
        self.mix = result.continuationToken.map { Mix(token: $0, requiresAuth: requiresAuth) }
        self.startCurrentEntry()
    }

    func queueDidAdvance(intent: MusicPlaybackIntent) async {
        if self.mix != nil, self.player.playbackQueue.upcomingCount <= 10 {
            _ = await self.fetchMixContinuation(intent: intent)
        }
        guard self.player.acceptsMusicPlaybackIntent(intent) else { return }
        await self.fillSmartWindow()
    }

    func fetchMixContinuation(intent _: MusicPlaybackIntent) async -> Bool {
        if let mixTask {
            return await mixTask.value
        }
        guard let mix, !mix.requiresAuth || self.player.authService?.hasPersonalAccount == true,
              let client = self.player.ytMusicClient
        else { return false }
        let context = self.player.queueContext
        let task = Task { [player = self.player] () -> Bool in
            let result = try? await client.getMixQueueContinuation(continuationToken: mix.token)
            guard let result, context == player.queueContext, self.mix == mix else { return false }
            return self.applyMixContinuation(result, from: mix)
        }
        self.mixTask = task
        let appended = await task.value
        if self.mixTask == task {
            self.mixTask = nil
        }
        return appended
    }

    func scheduleSmartFill() {
        Task { [player = self.player] in await player.queueLoader.fillSmartWindow() }
    }

    func fillSmartWindow() async {
        let player = self.player
        guard player.shuffleMode == .smart, player.ytMusicClient != nil, !self.isQueueLoading,
              !player.playbackQueue.excludesSuggestions,
              player.smartShuffleConfig().isEnabled
        else { return }
        if let smartTask {
            await smartTask.value
            return
        }
        let task = Task { [player = self.player] in await player.queueLoader.performSmartFill() }
        self.smartTask = task
        self.isApplyingSmartShuffle = true
        await task.value
        if self.smartTask == task {
            self.smartTask = nil
            self.isApplyingSmartShuffle = false
        }
    }
}

private extension MusicQueueLoader {
    func continueEndedQueue() {
        guard let pending = self.pendingAdvance else { return }
        self.cancelPendingAdvance()
        guard self.player.state == .ended, !self.player.binding.wantsPlayback,
              self.player.acceptsMusicPlaybackIntent(pending.intent), self.player.playingEntryID == pending.source,
              let next = self.player.playbackQueue.entry(after: pending.source, wrapping: false)
        else { return }
        self.player.transport.adopt(next, .resume(at: 0))
    }

    func beginContext(_ queue: PlaybackQueue) {
        self.player.queueEditor.recordUndo()
        self.player.transport.clearBackStack()
        self.cancelPendingWork()
        self.player.renewQueueContext()
        self.player.playbackQueue = queue
    }

    func startCurrentEntry() {
        if let entry = self.player.playbackQueue.current {
            self.player.transport.start(MusicTransport.Item(song: entry.song, entryID: entry.id, episode: nil))
        }
        self.player.queueEditor.didMutate()
    }

    func applyMixContinuation(_ result: RadioQueueResult, from mix: Mix) -> Bool {
        var seen = Set(self.player.queue.map(\.videoId))
        let entries = result.songs.filter { seen.insert($0.videoId).inserted }.map { QueueEntry(song: $0) }
        self.mix = result.continuationToken.map { Mix(token: $0, requiresAuth: mix.requiresAuth) }
        self.player.queueEditor.commit(recordingUndo: false) { $0.append(entries) }
        return !entries.isEmpty
    }

    func fetchRadio(_ videoId: String, excluding excluded: Set<String>) async -> [QueueEntry] {
        guard let client = self.player.ytMusicClient,
              let songs = try? await client.getRadioQueue(videoId: videoId), !Task.isCancelled
        else { return [] }
        var seen = excluded.union([videoId])
        return songs.filter { seen.insert($0.videoId).inserted }.map { QueueEntry(song: $0) }
    }

    var isSmartFillActive: Bool {
        self.player.shuffleMode == .smart && self.player.smartShuffleConfig().isEnabled && !Task.isCancelled
    }

    func performSmartFill() async {
        let config = self.player.smartShuffleConfig()
        var failedSeeds: Set<String> = []
        var errorBudget = 3
        var safety = self.player.queueEntries.count + (config.suggestionsAhead + 2) * (config.suggestEveryN + config.burst) + 10
        while safety > 0, errorBudget > 0, self.isSmartFillActive, let client = self.player.ytMusicClient,
              let seed = self.nextSmartSeed(config: config, failedSeeds: failedSeeds)
        {
            safety -= 1
            guard let candidates = try? await client.getRadioQueue(videoId: seed.song.videoId) else {
                failedSeeds.insert(seed.song.videoId)
                errorBudget -= 1
                continue
            }
            guard self.isSmartFillActive else { break }
            self.insertSuggestions(candidates, after: seed, burst: max(1, config.burst))
        }
        self.player.session.saveSoon()
    }

    func nextSmartSeed(config: SmartShuffle.Config, failedSeeds: Set<String>) -> QueueEntry? {
        let entries = self.player.queueEntries
        let current = self.player.currentIndex
        let suggestionsAhead = entries.dropFirst(current + 1).count { $0.source == .suggested }
        guard suggestionsAhead < max(1, config.suggestionsAhead) else { return nil }
        return SmartShuffle.nextSuggestionSlot(
            in: entries, afterIndex: current, everyN: max(1, config.suggestEveryN),
            exhaustedSeeds: self.exhaustedSeeds.union(failedSeeds)
        ).map { entries[$0] }
    }

    func insertSuggestions(_ candidates: [Song], after seed: QueueEntry, burst: Int) {
        guard let seedIndex = self.player.playbackQueue.index(of: seed.id), seedIndex >= self.player.currentIndex else { return }
        let excluded = Set(self.player.queue.map(\.videoId)).union(self.seenSuggestions)
        let chosen = SmartShuffle.dedupeSuggestions(candidates, against: excluded).prefix(burst)
        guard !chosen.isEmpty else {
            self.exhaustedSeeds.insert(seed.song.videoId)
            return
        }
        self.seenSuggestions.formUnion(chosen.map(\.videoId))
        self.player.playbackQueue.insert(chosen.map { QueueEntry(song: $0, source: .suggested) }, after: seed.id)
        self.player.webSync.syncInjection()
    }
}
