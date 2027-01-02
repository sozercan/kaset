import SwiftUI

typealias YouTubeSubscriptions = (channels: [YouTubeChannel], videos: [YouTubeVideo])

struct YouTubeSubscriptionsView: View {
    let loader: YouTubeLoader<YouTubeSubscriptions>

    var body: some View {
        YouTubeLoaderView(loader: self.loader) { feed in
            let hideShorts = SettingsManager.shared.hideYouTubeShorts
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !feed.channels.isEmpty {
                        self.channelRail(feed.channels)
                    }
                    Group {
                        if self.loader.next == nil, feed.videos.forDiscovery(showShorts: !hideShorts).isEmpty {
                            YouTubeEmptyState(
                                title: String(localized: "No subscription videos"),
                                systemImage: "rectangle.stack.badge.play",
                                description: Text("Videos from channels you subscribe to appear here.", comment: "Empty subscriptions feed description")
                            )
                        } else {
                            YouTubeVideoGrid(videos: feed.videos, next: self.loader.next, filterShorts: hideShorts, isLoadingMore: self.loader.state == .loadingMore) {
                                await self.loader.loadMore()
                            }
                        }
                    }
                    .padding(.horizontal, DetailContentLayout.horizontalInset)
                }
                .padding(.vertical, 20)
            }
            .topFade(style: .themeOnly)
        }
        .navigationTitle(Text("Subscriptions", comment: "YouTube subscriptions title"))
    }

    private func channelRail(_ channels: [YouTubeChannel]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(channels) { channel in
                    NavigationLink(value: YouTubeRoute.channel(channelId: channel.channelId)) {
                        VStack(spacing: 6) {
                            YouTubeChannelAvatar(url: channel.thumbnailURL, size: 56)
                            Text(channel.name)
                                .font(.system(size: 11))
                                .foregroundStyle(.artworkPrimary)
                                .lineLimit(1)
                                .frame(width: 72)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(channel.name)
                }
            }
            .padding(.horizontal, DetailContentLayout.horizontalInset)
            .padding(.vertical, 2)
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.subscriptionsRail)
    }
}

extension AccessibilityID.YouTubeContent {
    static let subscriptionsRail = "youtubeContent.subscriptionsRail"
}
