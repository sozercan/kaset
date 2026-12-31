import Foundation
import Observation

@MainActor
@Observable
final class PodcastsViewModel {
    let client: any YTMusicClientProtocol
    private(set) var availabilityService: PodcastsAvailabilityService?
    private(set) var accountId: String?
    private var pages: PagedViewModel<PodcastSection>

    init(
        client: any YTMusicClientProtocol,
        availabilityService: PodcastsAvailabilityService? = nil,
        accountId: String? = nil
    ) {
        self.client = client
        self.availabilityService = availabilityService
        self.accountId = accountId
        self.pages = Self.pages(client)
    }

    var loadingState: LoadingState {
        self.pages.loadingState
    }

    var items: [PodcastSection] {
        self.pages.items
    }

    var hasMore: Bool {
        self.pages.hasMore
    }

    func configure(availabilityService: PodcastsAvailabilityService?, accountId: String?) {
        let accountChanged = self.accountId != accountId
        self.availabilityService = availabilityService
        self.accountId = accountId
        guard accountChanged else { return }
        self.pages.reset()
        self.client.resetSessionStateForAccountSwitch()
        self.pages = Self.pages(self.client)
    }

    func load() async {
        let pages = self.pages
        await pages.load()
        self.recordAvailability(of: pages)
    }

    func loadMore() async {
        await self.pages.loadMore()
    }

    func refresh() async {
        let pages = self.pages
        await pages.refresh()
        self.recordAvailability(of: pages)
    }

    private static func pages(_ client: any YTMusicClientProtocol) -> PagedViewModel<PodcastSection> {
        PagedViewModel(client: client) { continuation, _ in
            do {
                return try await client.podcastSections(continuation: continuation)
            } catch let YTMusicError.apiError(_, code) where code == 404 && continuation == nil {
                return Page(items: [])
            }
        }
    }

    private func recordAvailability(of pages: PagedViewModel<PodcastSection>) {
        guard pages === self.pages, pages.loadingState == .loaded else { return }
        if pages.items.isEmpty {
            self.availabilityService?.markUnavailable(for: self.accountId)
        } else {
            self.availabilityService?.markAvailable(for: self.accountId)
        }
    }
}
