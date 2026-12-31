import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.service))
@MainActor
struct PodcastsAvailabilityServiceTests {
    typealias Availability = PodcastsAvailabilityService.Availability

    private static let sections = Page(items: [PodcastSection(id: "top", title: "Top Shows", items: [])])

    private func client(sections: Page<PodcastSection> = Page(items: []), error: (any Error)? = nil) -> MockYTMusicClient {
        let client = MockYTMusicClient()
        client.podcastResponse = sections
        client.shouldThrowError = error
        return client
    }

    private func block(_ client: MockYTMusicClient, started: AsyncGate, release: AsyncGate) {
        client.beforePodcastSectionsReturn = {
            await started.open()
            await release.wait()
        }
    }

    @Test(arguments: [(200, Availability.available), (204, .unknown), (404, .unavailable), (500, .unknown)])
    func probeMapsResponseToAvailability(status: Int, expected: Availability) async {
        let service = PodcastsAvailabilityService()
        #expect(service.availability == .unknown)
        let error = status < 300 ? nil : YTMusicError.apiError(message: "HTTP \(status)", code: status)
        let client = self.client(sections: status == 200 ? Self.sections : Page(items: []), error: error)
        #expect(await service.probe(for: "primary", using: client) == expected)
        #expect(service.availability == expected)
    }

    @Test
    func networkErrorKeepsKnownGoodState() async {
        let service = PodcastsAvailabilityService()
        service.markAvailable(for: "primary")
        let client = self.client(error: YTMusicError.networkError(underlying: URLError(.timedOut)))
        #expect(await service.probe(for: "primary", using: client) == .available)
    }

    @Test
    func lateProbeDoesNotOverrideNewerAccount() async {
        let service = PodcastsAvailabilityService()
        let stale = self.client(error: YTMusicError.apiError(message: "HTTP 404", code: 404))
        let started = AsyncGate()
        let release = AsyncGate()
        self.block(stale, started: started, release: release)
        let staleProbe = Task { await service.probe(for: "account-a", using: stale) }
        await started.wait()
        #expect(await service.probe(for: "account-b", using: self.client(sections: Self.sections)) == .available)
        await release.open()
        #expect(await staleProbe.value == .available)
        #expect(service.availability == .available)
    }

    @Test
    func resetInvalidatesLateProbeAndClearsState() async {
        let service = PodcastsAvailabilityService()
        let client = self.client(error: YTMusicError.apiError(message: "HTTP 404", code: 404))
        let started = AsyncGate()
        let release = AsyncGate()
        self.block(client, started: started, release: release)
        let probe = Task { await service.probe(for: "primary", using: client) }
        await started.wait()
        service.reset()
        await release.open()
        #expect(await probe.value == .unknown)
        service.markUnavailable(for: "primary")
        #expect(service.availability == .unknown)
    }

    @Test
    func markUpdatesStateUntilReset() {
        let service = PodcastsAvailabilityService()
        service.markAvailable(for: "primary")
        #expect(service.availability == .available)
        service.markUnavailable(for: "primary")
        #expect(service.availability == .unavailable)
        service.reset()
        #expect(service.availability == .unknown)
    }
}
