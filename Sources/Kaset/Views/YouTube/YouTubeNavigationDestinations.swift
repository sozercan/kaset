import SwiftUI

enum YouTubeRoute: Hashable {
    case watch(YouTubePlayingVideo)
    case channel(channelId: String)
    case playlist(YouTubePlaylistReference)
    case shorts([YouTubeShort], startingAt: String)

    init(_ playlist: YouTubePlaylist) {
        self = switch playlist.source {
        case let .playlist(reference): .playlist(reference)
        case let .mix(_, videoId): .watch(.init(videoId: videoId))
        }
    }
}

extension View {
    func youtubeNavigationDestinations(client: any YouTubeClientProtocol) -> some View {
        modifier(YouTubeNavigationDestinationsModifier(client: client))
    }

    func navigationSwipeBack(path: Binding<[YouTubeRoute]>) -> some View {
        self.environment(
            \.navigationSwipeBackAction,
            NavigationSwipeBackAction(
                canGoBack: { !path.wrappedValue.isEmpty },
                goBack: { _ = path.wrappedValue.popLast() }
            )
        )
    }
}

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

private struct YouTubeRouteDestination: View {
    let route: YouTubeRoute
    let client: any YouTubeClientProtocol

    var body: some View {
        switch self.route {
        case let .watch(video):
            YouTubeWatchView(video: video, client: self.client)
                .id(video.videoId)
        case let .channel(channelId):
            YouTubeChannelView(channelId: channelId, client: self.client)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .youtubePagePlayerBarInset()
        case let .playlist(reference):
            YouTubePlaylistDetailView(reference: reference, client: self.client)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .youtubePagePlayerBarInset()
        case let .shorts(shorts, videoId):
            YouTubeShortsPager(shorts: shorts, startingAt: videoId)
                .navigationTitle(Text("Shorts", comment: "YouTube Shorts title"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .youtubePagePlayerBarInset(keepsBar: true)
        }
    }
}
