import Foundation
import Observation

@MainActor
@Observable
final class PodcastsAvailabilityService {
    enum Availability: Equatable {
        case unknown
        case available
        case unavailable
    }

    private enum AccountScope: Equatable {
        case unconfigured
        case loggedOut
        case account(String)
    }

    private(set) var availability: Availability = .unknown
    private var accountScope = AccountScope.unconfigured
    @ObservationIgnored private var probeTask: Task<Availability?, Never>?

    func activateAccount(_ accountId: String?) {
        let scope = AccountScope.account(accountId ?? "primary")
        guard self.accountScope != scope else { return }
        self.accountScope = scope
        self.cancelProbe()
    }

    @discardableResult
    func probe(for accountId: String?, using client: any YTMusicClientProtocol) async -> Availability {
        self.activateAccount(accountId)
        self.cancelProbe()
        let task = Task { () -> Availability? in
            do {
                return try await client.podcastSections(continuation: nil).items.isEmpty ? nil : .available
            } catch let YTMusicError.apiError(_, code) where code == 404 {
                return .unavailable
            } catch {
                return nil
            }
        }
        self.probeTask = task
        let outcome = await task.value
        guard self.probeTask == task else { return self.availability }
        self.probeTask = nil
        if let outcome {
            self.availability = outcome
        }
        return self.availability
    }

    func markUnavailable(for accountId: String?) {
        self.apply(.unavailable, for: accountId)
    }

    func markAvailable(for accountId: String?) {
        self.apply(.available, for: accountId)
    }

    func reset() {
        self.accountScope = .loggedOut
        self.cancelProbe()
        self.availability = .unknown
    }

    private func apply(_ availability: Availability, for accountId: String?) {
        let scope = AccountScope.account(accountId ?? "primary")
        switch self.accountScope {
        case .loggedOut:
            return
        case .account where self.accountScope != scope:
            return
        case .unconfigured, .account:
            self.accountScope = scope
        }
        self.cancelProbe()
        self.availability = availability
    }

    private func cancelProbe() {
        self.probeTask?.cancel()
        self.probeTask = nil
    }
}
