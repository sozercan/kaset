import Foundation

struct YouTubeIntentClock: Equatable {
    static let maximumFutureSkewMilliseconds = 5000.0

    private(set) var issuedAt: Double = 0
    private var remoteIssuedAt: Double?

    static var nowMilliseconds: Double {
        Date().timeIntervalSince1970 * 1000
    }

    mutating func beginLocal(now: Double = Self.nowMilliseconds) {
        self.issuedAt = self.issuedAt > now + Self.maximumFutureSkewMilliseconds ? now : max(self.issuedAt, now)
        self.remoteIssuedAt = nil
    }

    @discardableResult
    mutating func observe(eventAt candidate: Double, now: Double = Self.nowMilliseconds) -> Bool {
        guard candidate.isFinite,
              candidate <= now + Self.maximumFutureSkewMilliseconds,
              candidate >= self.issuedAt
        else { return false }
        self.issuedAt = candidate
        self.remoteIssuedAt = nil
        return true
    }

    func accepts(remoteAt candidate: Double, now: Double = Self.nowMilliseconds) -> Bool {
        guard candidate.isFinite, candidate <= now + Self.maximumFutureSkewMilliseconds else { return false }
        return candidate > self.issuedAt || (candidate == self.issuedAt && self.remoteIssuedAt == candidate)
    }

    mutating func admit(remoteAt candidate: Double, now: Double = Self.nowMilliseconds) -> Bool {
        guard self.accepts(remoteAt: candidate, now: now) else { return false }
        self.issuedAt = max(self.issuedAt, candidate)
        self.remoteIssuedAt = candidate
        return true
    }

    func isStale(eventAt event: Double) -> Bool {
        floor(event) < floor(self.issuedAt)
    }
}
