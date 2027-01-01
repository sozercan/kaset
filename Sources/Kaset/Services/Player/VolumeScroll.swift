import AppKit

extension YouTubePlayerService {
    func scrollVolume(by delta: Double) {
        let change = self.volumeWheel.adjustment(from: self.volume, delta: delta)
        guard change.level != self.volume else { return }
        self.volume = change.level
        if self.volume == 0 { self.volumeBeforeMute = change.restore }
    }

    func toggleMute() {
        self.volume = self.volume == 0 ? self.volumeBeforeMute : 0
    }
}

struct VolumeScroll {
    @MainActor mutating func apply(_ delta: Double, to player: PlayerService) {
        let current = player.volume
        let change = self.adjustment(from: current, delta: delta)
        guard change.level != current else { return }
        if change.level == 0 { player.beginVolumeAdjustment(restoring: change.restore) }
        player.setVolumeImmediately(change.level)
    }

    private var lastEvent: TimeInterval?
    private var lastLevel: Double?
    private var initialLevel = 0.0

    mutating func adjustment(from volume: Double, delta: Double, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> (level: Double, restore: Double) {
        let continues = self.lastEvent.map { time - $0 < 0.4 } == true && self.lastLevel.map { abs($0 - volume) < 0.0001 } == true
        if !continues || self.initialLevel == 0 || volume == 0 {
            self.initialLevel = volume
        }
        let level = Self.adjusted(volume, by: delta)
        self.lastEvent = time
        self.lastLevel = level
        return (level, self.initialLevel)
    }

    static func delta(for event: NSEvent) -> Double? {
        guard event.momentumPhase.isEmpty, event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else { return nil }
        return self.delta(x: event.scrollingDeltaX, y: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas, inverted: event.isDirectionInvertedFromDevice)
    }

    static func delta(x: CGFloat, y: CGFloat, precise: Bool, inverted: Bool) -> Double? {
        guard abs(y) > abs(x) else { return nil }
        let amount = precise ? min(abs(y) / 400, 0.05) : 0.05
        return (y > 0) != inverted ? amount : -amount
    }

    static func adjusted(_ volume: Double, by delta: Double) -> Double {
        let value = volume + delta
        if value <= Double(Float.ulpOfOne) { return 0 }
        if value < 0.01 { return delta < 0 ? 0 : 0.01 }
        return min(1, value)
    }
}
