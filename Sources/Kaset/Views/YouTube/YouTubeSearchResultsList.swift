import SwiftUI

struct YouTubeSearchResultsList: View {
    @Environment(\.themedTopFadeHeight) private var topInset
    let viewModel: YouTubeSearchViewModel

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                self.channels
                self.videos
                self.shorts
                self.playlists

                if self.viewModel.results.next != nil {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                        .task(id: self.viewModel.results.next) {
                            await self.viewModel.loadMore()
                        }
                }
            }
            .padding(.top, self.topInset)
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .topFade(style: .themeOnly)
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.searchResults)
    }

    @ViewBuilder private var channels: some View {
        if !self.viewModel.results.channels.isEmpty {
            self.sectionHeader(String(localized: "Channels"))
            ForEach(self.viewModel.results.channels) { channel in
                NavigationLink(value: YouTubeRoute.channel(channelId: channel.channelId)) {
                    ChannelRowView(channel: channel)
                }
                .buttonStyle(.interactiveRow)
            }
        }
    }

    @ViewBuilder private var videos: some View {
        if !self.viewModel.results.videos.isEmpty {
            if self.viewModel.selectedFilter == .all {
                self.sectionHeader(String(localized: "Videos"))
            }
            ForEach(self.viewModel.results.videos) { video in
                NavigationLink(value: YouTubeRoute.watch(.init(video))) {
                    VideoRowView(video: video)
                }
                .buttonStyle(.interactiveRow)
            }
        }
    }

    @ViewBuilder private var shorts: some View {
        let shorts = self.viewModel.results.shorts
        if !shorts.isEmpty {
            self.sectionHeader(String(localized: "Shorts"))
            ForEach(shorts) { short in
                NavigationLink(value: YouTubeRoute.shorts(shorts, startingAt: short.videoId)) {
                    ShortRowView(short: short)
                }
                .buttonStyle(.interactiveRow)
            }
        }
    }

    @ViewBuilder private var playlists: some View {
        if !self.viewModel.results.playlists.isEmpty {
            if self.viewModel.selectedFilter == .all {
                self.sectionHeader(String(localized: "Playlists"))
            }
            ForEach(self.viewModel.results.playlists) { playlist in
                NavigationLink(value: YouTubeRoute(playlist)) {
                    YouTubePlaylistRowView(playlist: playlist)
                }
                .buttonStyle(.interactiveRow)
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .padding(.top, 8)
    }
}
