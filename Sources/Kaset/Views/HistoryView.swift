import SwiftUI

struct HistoryView: View {
    @State private var viewModel: HistoryViewModel
    @Environment(PlayerService.self) private var playerService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(viewModel: HistoryViewModel) {
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        MusicRootStack(item: .history, title: "Listening History", client: self.viewModel.client) { _ in
            FeedStateView(state: self.viewModel.loadingState, retry: self.refresh) {
                LoadingView()
            } content: {
                self.content
            }
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    self.refreshButton
                }
            }
        }
        .task {
            if self.viewModel.loadingState == .idle {
                await self.viewModel.load()
                self.viewModel.syncObservedPlayback(videoId: self.playerService.currentTrack?.videoId)
            }
        }
        .onAppear {
            self.viewModel.schedulePlaybackRefreshIfNeeded(for: self.playerService.currentTrack?.videoId)
        }
        .onChange(of: self.playerService.currentTrack?.videoId) { _, videoId in
            self.viewModel.schedulePlaybackRefreshIfNeeded(for: videoId)
        }
        .refreshable {
            await self.viewModel.refresh()
        }
    }

    private func refresh() {
        Task { await self.viewModel.refresh() }
    }

    private var refreshButton: some View {
        let isRefreshing = self.viewModel.isRefreshingHistory
        let isSpinning = isRefreshing && !self.reduceMotion
        let animation: Animation = isSpinning ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default
        return Button(action: self.refresh) {
            Image(systemName: "arrow.clockwise")
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
                .animation(self.reduceMotion ? nil : animation, value: isSpinning)
        }
        .help(String(localized: "Refresh"))
        .accessibilityLabel(String(localized: "Refresh"))
        .disabled(isRefreshing)
    }

    private var header: some View {
        HStack(spacing: 16) {
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 80, height: 80)
                .overlay {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 32))
                        .foregroundStyle(.white)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "History"))
                    .font(.title2)
                    .fontWeight(.bold)
                let todayCount = self.viewModel.items.first?.items.count ?? 0
                Text(String(localized: "\(todayCount) songs listened today"))
                    .font(.subheadline)
                    .foregroundStyle(.artworkSecondary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                self.header
                ForEach(self.viewModel.items, content: self.section)
                if self.viewModel.hasMore || self.viewModel.loadingState == .loadingMore {
                    LoadMoreFooter(
                        isLoading: self.viewModel.loadingState == .loadingMore || self.viewModel.isRefreshingHistory,
                        title: "Load More",
                        loadingTitle: "Loading more...",
                        autoLoad: true,
                        autoLoadTrigger: self.viewModel.items.count
                    ) {
                        await self.viewModel.loadMore()
                    }
                }
            }
            .padding(.vertical, 20)
        }
        .topFade(style: .themeOnly)
        .accessibilityIdentifier(AccessibilityID.History.scrollView)
    }

    @ViewBuilder
    private func section(_ section: HomeSection) -> some View {
        Text(section.title)
            .font(.title3)
            .fontWeight(.semibold)
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 8)
        let songs = section.items.compactMap { item -> Song? in
            if case let .song(song) = item {
                song
            } else {
                nil
            }
        }
        ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
            self.row(song, queue: songs, index: index)
                .id("\(section.id)-\(index)")
            if index < songs.count - 1 {
                ArtworkDivider().padding(.leading, 72)
            }
        }
    }

    private func row(_ song: Song, queue: [Song], index: Int) -> some View {
        HoverObservingRow { isHovered in
            Button {
                self.play(queue, at: index)
            } label: {
                HStack(spacing: 12) {
                    SongThumbnailView(song: song)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(song.title).font(.system(size: 14)).lineLimit(1)
                            if song.isExplicit {
                                ExplicitBadge()
                            }
                        }
                        Text(song.artistsDisplay).foregroundStyle(.artworkSecondary).lineLimit(1)
                    }
                    Spacer()
                    Text(song.durationDisplay).foregroundStyle(.artworkSecondary)
                    LikeButton(song: song, isRowHovered: isHovered)
                    Image(systemName: "play.circle")
                        .font(.title2)
                        .foregroundStyle(.artworkSecondary)
                }
                .font(.system(size: 12))
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .contextMenu {
            SongContextMenu(song: song, client: self.viewModel.client, play: { self.play(queue, at: index) })
        }
    }

    private func play(_ queue: [Song], at index: Int) {
        Task { await self.playerService.playQueue(queue, startingAt: index) }
    }
}
