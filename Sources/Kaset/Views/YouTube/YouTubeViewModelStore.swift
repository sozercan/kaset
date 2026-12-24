import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class YouTubeViewModelStore {
    let client: any YouTubeClientProtocol
    var navigationPath = NavigationPath()
    private(set) var home: YouTubeHomeViewModel
    private(set) var search: YouTubeSearchViewModel
    private(set) var explore: YouTubeLoader<[YouTubeVideo]>
    private(set) var shorts: YouTubeLoader<[YouTubeVideo]>
    private(set) var subscriptions: YouTubeLoader<YouTubeSubscriptions>
    private(set) var history: YouTubeLoader<[YouTubeVideo]>
    private(set) var playlists: YouTubeLoader<[YouTubePlaylist]>
    var exploreDestination: YouTubeDestination = .gaming {
        didSet {
            guard oldValue != self.exploreDestination else { return }
            self.explore.reset()
            self.explore = Self.explore(self.client, self.exploreDestination)
        }
    }

    init(client: any YouTubeClientProtocol) {
        self.client = client
        self.home = YouTubeHomeViewModel(client: client)
        self.search = YouTubeSearchViewModel(client: client)
        self.explore = Self.explore(client, .gaming)
        self.shorts = YouTubeLoader { try await client.getShorts() }
        self.history = YouTubeLoader(pages: { token in
            if let token {
                return try await client.getFeedContinuation(continuation: token)
            }
            return try await client.getFeed(.history, forceRefresh: false)
        })
        self.playlists = YouTubeLoader { try await client.getUserPlaylists() }
        self.subscriptions = YouTubeLoader(fetch: { token in
            if let token {
                let page = try await client.getFeedContinuation(continuation: token)
                return (([], page.items), page.next)
            }
            async let channels = client.getSubscribedChannels()
            let page = try await client.getFeed(.subscriptions, forceRefresh: false)
            return await (((try? channels) ?? [], page.items), page.next)
        }, merge: { ($0.channels, YouTubeFeedParser.unique($0.videos + $1.videos)) })
    }

    func resetForAccountChange() {
        self.home.cancelLoad()
        self.search.cancelSearch()
        [self.explore, self.shorts, self.history].forEach { $0.reset() }
        self.subscriptions.reset()
        self.playlists.reset()
        let fresh = YouTubeViewModelStore(client: self.client)
        self.navigationPath = NavigationPath()
        (self.home, self.search, self.explore, self.shorts) = (fresh.home, fresh.search, Self.explore(self.client, self.exploreDestination), fresh.shorts)
        (self.subscriptions, self.history, self.playlists) = (fresh.subscriptions, fresh.history, fresh.playlists)
    }

    func refreshGuestContent() async {
        await self.home.refresh()
        await self.explore.refresh()
        if !SettingsManager.shared.hideYouTubeShorts {
            await self.shorts.refresh()
        }
    }

    private static func explore(_ client: any YouTubeClientProtocol, _ destination: YouTubeDestination) -> YouTubeLoader<[YouTubeVideo]> {
        YouTubeLoader { try await client.getFeed(.destination(destination), forceRefresh: false).items }
    }
}
