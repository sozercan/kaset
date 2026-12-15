import Foundation
import Testing
@testable import Kaset

@Suite("Music queue editing", .serialized, .tags(.service))
@MainActor
struct MusicQueueEditorTests {
    private let harness = PlayerHarness()

    private var player: PlayerService {
        self.harness.player
    }

    private var editor: MusicQueueEditor {
        self.harness.player.queueEditor
    }

    private var ids: [String] {
        self.player.queue.map(\.videoId)
    }

    private func start(_ ids: String..., at index: Int = 0) async {
        await self.player.playQueue(ids.map { TestFixtures.makeSong(id: $0, duration: 200) }, startingAt: index)
        self.harness.confirm()
    }

    @Test("Adding, removing, and reordering never disturb the playing entry")
    func editsKeepPlayback() async throws {
        defer { self.harness.tearDown() }
        await self.start("a", "b", "c")
        let owner = try #require(self.player.queueEntryIDOwningCurrentPlayback)
        self.harness.web.reset()

        self.editor.insertNextInQueue(PlayerHarness.songs("n"))
        self.editor.appendToQueue(PlayerHarness.songs("z"))
        #expect(self.ids == ["a", "n", "b", "c", "z"])

        let removed = Set(self.player.queueEntries.filter { $0.song.videoId == "b" }.map(\.id))
        self.editor.removeFromQueue(entryIDs: removed)
        let last = try #require(self.player.queueEntries.last)
        self.editor.reorderQueue(entryID: last.id, before: self.player.queueEntries[1].id)
        self.editor.reorderQueue(entryID: owner, before: nil)
        #expect(self.ids == ["a", "z", "n", "c"])
        #expect(self.player.queueEntryIDOwningCurrentPlayback == owner)
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Undo and redo restore queue snapshots and the playing entry")
    func undoRedo() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b")
        self.editor.appendToQueue(PlayerHarness.songs("c"))
        #expect(self.editor.canUndo)

        await self.editor.undoQueue(intent: self.player.beginMusicPlaybackIntent())
        #expect(self.ids == ["a", "b"])
        #expect(self.editor.canRedo)
        #expect(self.player.currentTrack?.videoId == "a")

        await self.editor.redoQueue(intent: self.player.beginMusicPlaybackIntent())
        #expect(self.ids == ["a", "b", "c"])
        #expect(!self.editor.canRedo)
    }

    @Test("Undo of a replaced queue resumes the previous track at its position")
    func undoReplacedQueue() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b")
        self.harness.confirm(progress: 30)
        await self.start("x")

        await self.editor.undoQueue(intent: self.player.beginMusicPlaybackIntent())
        #expect(self.ids == ["a", "b"])
        #expect(self.player.currentTrack?.videoId == "a")
        #expect(self.harness.load?.startAt == 30)
    }

    @Test("Clearing keeps only the current track, and stop-and-clear can be undone")
    func clearing() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b", "c", at: 1)
        self.player.clearQueue()
        #expect(self.ids == ["b"])
        #expect(self.player.currentTrack?.videoId == "b")

        await self.player.stopAndClearQueue(intent: self.player.beginMusicPlaybackIntent())
        #expect(self.player.queue.isEmpty)
        #expect(self.player.currentTrack == nil)
        #expect(self.editor.canUndo)
    }

    @Test("Undoing a clear restores the mix continuation")
    func undoClearRestoresMix() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b")
        let mix = MusicQueueLoader.Mix(token: "mock-continuation", requiresAuth: false)
        self.player.queueLoader.mix = mix

        self.player.clearQueue()
        #expect(self.player.queueLoader.mix == nil)

        await self.editor.undoQueue(intent: self.player.currentMusicPlaybackIntent)
        #expect(self.ids == ["a", "b"])
        #expect(self.player.queueLoader.mix == mix)
    }

    @Test("Shuffle modes reorder upcoming entries and turning shuffle off restores the order")
    func shuffleModes() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b", "c", "d", at: 1)
        self.player.toggleShuffle()
        #expect(self.player.shuffleMode == .on)
        #expect(self.player.currentIndex == 0)
        #expect(self.player.currentTrack?.videoId == "b")

        self.player.toggleShuffle()
        #expect(self.ids == ["a", "b", "c", "d"])
        #expect(self.player.currentIndex == 1)

        self.player.smartShuffleConfig = { SmartShuffle.Config(isEnabled: true, suggestEveryN: 2, burst: 1, suggestionsAhead: 1) }
        self.player.cycleShuffleMode()
        self.player.cycleShuffleMode()
        #expect(self.player.shuffleMode == .smart)
        self.player.cycleShuffleMode()
        #expect(self.player.shuffleMode == .off)
    }

    @Test("Repeat cycles off, all, one")
    func repeatCycle() {
        defer { self.harness.tearDown() }
        let modes = (0 ..< 3).map { _ in
            self.player.cycleRepeatMode()
            return self.player.repeatMode
        }
        #expect(modes == [.all, .one, .off])
    }

    @Test("Duplicates collapse onto the playing entry")
    func duplicates() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b", "a", at: 2)
        let owner = self.player.queueEntryIDOwningCurrentPlayback
        #expect(self.player.queueHasDuplicateEntries)
        self.editor.removeDuplicateQueueEntries()
        #expect(self.ids == ["a", "b"])
        #expect(self.player.queueEntryIDOwningCurrentPlayback == owner)
    }
}
