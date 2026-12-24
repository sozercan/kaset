import AVFoundation
import Observation

struct NativeTrackTransition: Equatable {
    enum Style: String, CaseIterable {
        case gapless, linear, smooth

        var label: String.LocalizationValue {
            switch self {
            case .gapless: "Gapless"
            case .linear: "Linear Crossfade"
            case .smooth: "Smooth Crossfade"
            }
        }
    }

    static let gapless = Self(style: .gapless, seconds: 0)
    static let secondsRange = 1 ... 12

    let style: Style
    let seconds: Int

    func incomingGain(at fraction: Double) -> Float {
        let x = min(1, max(0, fraction))
        return Float(self.style == .smooth ? x * x * (3 - 2 * x) : x)
    }
}

@MainActor
@Observable
final class NativeNextTrack {
    struct Target: Equatable {
        let entryID: UUID
        let videoID: String
        let transition: NativeTrackTransition
    }

    let target: Target
    let stream: NativeAudioStream
    let item: AVPlayerItem
    private let outgoing: AVQueuePlayer
    let incoming: AVQueuePlayer?
    private(set) var status = AVPlayerItem.Status.unknown
    private var observation: NSKeyValueObservation?
    private(set) var isFading = false
    private var ramp: Task<Void, Never>?
    private var volume: Float
    private var gain: Float = 0

    init?(target: Target, stream: NativeAudioStream, engine: AVQueuePlayer) {
        self.stream = stream
        self.target = target
        self.outgoing = engine
        self.volume = engine.volume
        let item = AVPlayerItem(url: stream.url)
        self.item = item
        if target.transition.style == .gapless {
            guard let current = engine.currentItem, engine.canInsert(item, after: current) else { return nil }
            self.incoming = nil
            engine.insert(item, after: current)
            engine.actionAtItemEnd = .advance
        } else {
            let incoming = AVQueuePlayer(items: [item])
            incoming.actionAtItemEnd = .pause
            incoming.allowsExternalPlayback = false
            incoming.volume = 0
            incoming.isMuted = engine.isMuted
            self.incoming = incoming
        }
        self.observation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            let status = item.status
            Task { @MainActor in self?.status = status }
        }
    }

    func promote() -> AVQueuePlayer? {
        guard self.item.status != .failed else { return nil }
        self.ramp?.cancel()
        if let incoming {
            self.outgoing.pause()
            self.outgoing.removeAllItems()
            return incoming
        }
        guard self.outgoing.items().last === self.item else { return nil }
        self.outgoing.actionAtItemEnd = .pause
        if self.outgoing.currentItem !== self.item {
            self.outgoing.advanceToNextItem()
        }
        return self.outgoing
    }

    func discard() {
        self.ramp?.cancel()
        self.incoming?.pause()
        self.incoming?.removeAllItems()
        self.outgoing.actionAtItemEnd = .pause
        if self.incoming == nil {
            self.outgoing.remove(self.item)
        }
        self.outgoing.volume = self.volume
    }

    func setVolume(_ volume: Float) {
        self.volume = volume
        self.outgoing.volume = volume * (1 - self.gain)
        self.incoming?.volume = volume * self.gain
    }

    func pause() {
        self.ramp?.cancel()
        self.ramp = nil
        self.incoming?.pause()
    }

    func playIfNeeded(remaining: TimeInterval, duration: TimeInterval) {
        guard let incoming, self.ramp == nil, self.item.status == .readyToPlay,
              remaining.isFinite, remaining > 0, self.item.duration.seconds.isFinite else { return }
        let length = min(Double(self.target.transition.seconds), duration / 2, self.item.duration.seconds / 2)
        guard remaining <= length, length > 0 else { return }
        self.isFading = true
        incoming.play()
        self.ramp = Task { [weak self] in
            while !Task.isCancelled, self?.step(duration: duration) == true {
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    private func step(duration: TimeInterval) -> Bool {
        guard let incoming else { return false }
        if self.outgoing.timeControlStatus == .waitingToPlayAtSpecifiedRate {
            self.pause()
            return false
        }
        let elapsed = incoming.currentTime().seconds
        let remaining = duration - self.outgoing.currentTime().seconds
        if incoming.timeControlStatus == .playing, elapsed.isFinite, elapsed > 0, remaining.isFinite {
            self.gain = self.target.transition.incomingGain(at: elapsed / (elapsed + max(0, remaining)))
        } else {
            self.gain = 0
        }
        self.setVolume(self.volume)
        return true
    }
}
