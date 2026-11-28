import SwiftUI

enum YouTubeRoute: Hashable {
    case watch(YouTubeVideo)
    case channel(channelId: String)
    case playlist(playlistId: String)
}

extension View {
    func youtubeNavigationDestinations(client: any YouTubeClientProtocol) -> some View {
        modifier(YouTubeNavigationDestinationsModifier(client: client))
    }
}

// MARK: - YouTubeNavigationDestinationsModifier

private struct YouTubeNavigationDestinationsModifier: ViewModifier {
    let client: any YouTubeClientProtocol

    @Environment(\.navigationSwipeBackAction) private var swipeBackAction

    func body(content: Content) -> some View {
        content.navigationDestination(for: YouTubeRoute.self) { route in
            YouTubeRouteDestination(route: route, client: self.client)
                .navigationSwipeBackTarget(self.swipeBackAction)
        }
    }
}

// MARK: - YouTubeRouteDestination

private struct YouTubeRouteDestination: View {
    let route: YouTubeRoute
    let client: any YouTubeClientProtocol

    var body: some View {
        switch self.route {
        case let .watch(video):
            YouTubeWatchView(video: video, client: self.client)
        case let .channel(channelId):
            YouTubeChannelView(channelId: channelId, client: self.client)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .youtubePagePlayerBarInset()
        case let .playlist(playlistId):
            YouTubePlaylistDetailView(playlistId: playlistId, client: self.client)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .youtubePagePlayerBarInset()
        }
    }
}
