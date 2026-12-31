import SwiftUI

struct AllEpisodesView: View {
    let show: PodcastShow
    let client: any YTMusicClientProtocol
    @State private var episodes: [PodcastEpisode]
    @State private var continuationToken: String?
    @State private var loadFailed = false

    init(show: PodcastShow, initialEpisodes: [PodcastEpisode], continuationToken: String?, client: any YTMusicClientProtocol) {
        self.show = show
        self.client = client
        self._episodes = State(initialValue: initialEpisodes)
        self._continuationToken = State(initialValue: continuationToken)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                PodcastEpisodeList(episodes: self.episodes)
                if let token = self.continuationToken {
                    VStack {
                        if self.loadFailed {
                            Button(String(localized: "Try Again")) { Task { await self.loadMore(token) } }
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding()
                    .task(id: token) {
                        guard !self.loadFailed else { return }
                        await self.loadMore(token)
                    }
                }
            }
            .padding(.vertical, 24)
            .detailScrollContentInset()
            .deepColorText()
        }
        .topFade(style: .themeOnly)
        .accentBackground(from: self.show.thumbnailURL)
        .localizedNavigationTitle("All Episodes")
        .playerBarSafeArea {
            PlayerBar()
        }
    }

    private func loadMore(_ token: String) async {
        self.loadFailed = false
        do {
            let page = try await self.client.getPodcastEpisodesContinuation(token: token)
            var seen = Set(self.episodes.map(\.id))
            self.episodes += page.episodes.filter { seen.insert($0.id).inserted }
            self.continuationToken = page.continuationToken
        } catch {
            guard !(error is CancellationError) else { return }
            DiagnosticsLogger.api.error("Failed to load more episodes: \(error.localizedDescription)")
            self.loadFailed = true
        }
    }
}
