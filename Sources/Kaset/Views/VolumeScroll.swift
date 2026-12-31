import AppKit

enum VolumeScroll {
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
        return value < Double(Float.ulpOfOne) ? 0 : min(1, value)
    }
}
