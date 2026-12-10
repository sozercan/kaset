import SwiftUI

enum SeekScrub: Equatable {
    case idle
    case scrubbing(Double)
    case settling(TimeInterval, since: Date)

    static let settleTimeout: TimeInterval = 2.2
    private static let minimumSettleAge: TimeInterval = 0.35
    private static let settleTolerance: TimeInterval = 1.25

    static func scrubbing(to fraction: Double) -> SeekScrub {
        .scrubbing(min(max(0, fraction), 1))
    }

    func time(progress: TimeInterval, duration: TimeInterval) -> TimeInterval {
        switch self {
        case .idle: progress
        case let .scrubbing(fraction): fraction * duration
        case let .settling(target, _): target
        }
    }

    func fraction(progress: TimeInterval, duration: TimeInterval) -> Double {
        if case let .scrubbing(fraction) = self {
            return fraction
        }
        guard duration > 0 else { return 0 }
        return min(max(0, self.time(progress: progress, duration: duration) / duration), 1)
    }

    func reconciled(progress: TimeInterval, now: Date = .now) -> SeekScrub {
        guard case let .settling(target, since) = self else { return self }
        let age = now.timeIntervalSince(since)
        let confirmed = age >= Self.minimumSettleAge && abs(progress - target) <= Self.settleTolerance
        return confirmed || age >= Self.settleTimeout ? .idle : self
    }

    mutating func commit(duration: TimeInterval, now: Date = .now) -> TimeInterval? {
        guard case let .scrubbing(fraction) = self, duration > 0 else {
            self = .idle
            return nil
        }
        let target = fraction * duration
        self = .settling(target, since: now)
        return target
    }

    @MainActor
    static func canSeek(_ player: PlayerService) -> Bool {
        player.currentTrack != nil && player.duration > 0 && !player.isCurrentItemLive && !player.isShowingAd
    }
}

extension View {
    func seekScrubbing(
        _ scrub: Binding<SeekScrub>,
        progress: TimeInterval,
        identity: String,
        canSeek: Bool
    ) -> some View {
        self
            .onChange(of: progress) { _, newValue in
                let next = scrub.wrappedValue.reconciled(progress: newValue)
                if next != scrub.wrappedValue {
                    scrub.wrappedValue = next
                }
            }
            .onChange(of: identity) {
                scrub.wrappedValue = .idle
            }
            .onChange(of: canSeek) {
                scrub.wrappedValue = .idle
            }
            .task(id: scrub.wrappedValue) {
                guard case .settling = scrub.wrappedValue else { return }
                try? await Task.sleep(for: .seconds(SeekScrub.settleTimeout))
                if !Task.isCancelled {
                    scrub.wrappedValue = .idle
                }
            }
    }
}

extension TimeInterval {
    var playbackClock: String {
        (self.isFinite ? Swift.max(0, self) : 0).formattedDuration
    }
}
