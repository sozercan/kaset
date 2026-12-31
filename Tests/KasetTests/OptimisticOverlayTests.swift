import Testing
@testable import Kaset

@Suite(.tags(.model))
struct OptimisticOverlayTests {
    private func overlay() -> OptimisticOverlay<String> {
        OptimisticOverlay { [$0] }
    }

    @Test("An empty overlay preserves backend order without computing identities")
    func emptyOverlaySkipsIdentityLookup() {
        var overlay = OptimisticOverlay<String> { item in
            Issue.record("Unexpected identity lookup for \(item)")
            return [item]
        }
        let backend = ["b", "a", "b"]

        #expect(overlay.apply(to: backend) == backend)
        overlay.confirm(against: backend)
        #expect(overlay.isEmpty)
    }

    @Test("Adds are prepended and removals are hidden until the backend confirms them")
    func applyAndConfirm() {
        var overlay = self.overlay()
        overlay.add("new")
        overlay.remove(["old"])

        #expect(overlay.apply(to: ["old", "kept"]) == ["new", "kept"])
        #expect(overlay.membership(of: ["new"]) == .added)
        #expect(overlay.membership(of: ["old"]) == .removed)
        #expect(overlay.membership(of: ["kept"]) == nil)

        overlay.confirm(against: ["old", "kept"])
        #expect(overlay.apply(to: ["old", "kept"]) == ["new", "kept"])

        overlay.confirm(against: ["new", "kept"])
        overlay.confirm(against: ["old", "kept"])
        overlay.confirm(against: ["new", "kept"])
        #expect(overlay.apply(to: ["old", "kept"]) == ["new", "kept"])

        overlay.confirm(against: ["new", "kept"])
        #expect(overlay.isEmpty)
    }

    @Test("A newer change for the same identity replaces the older one")
    func latestChangeWins() {
        var overlay = self.overlay()
        overlay.add("song")
        overlay.remove(["song"])

        #expect(overlay.changes.count == 1)
        #expect(overlay.apply(to: ["song"]).isEmpty)
    }

    @Test("Discard drops selected changes and discardAll keeps exceptions")
    func discard() {
        var overlay = self.overlay()
        overlay.add("a")
        overlay.add("b")
        overlay.add("c")
        overlay.discard(["a"])
        overlay.discardAll(except: ["c"])

        #expect(overlay.apply(to: []) == ["c"])
    }
}
