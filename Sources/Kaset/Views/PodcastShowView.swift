import SwiftUI

struct PodcastShowView: View {
    private enum Phase {
        case loading
        case loaded(PodcastShowDetail)
        case failed(LoadingError)
    }

    let show: PodcastShow
    let client: any YTMusicClientProtocol
    @Environment(AuthService.self) private var authService
    @Environment(PlayerService.self) private var playerService
    @Environment(\.libraryViewModel) private var libraryViewModel: LibraryViewModel?
    @Environment(\.playerBarNavigationAction) private var playerBarNavigationAction
    @State private var phase = Phase.loading
    @State private var isSubscribed = false
    @State private var isSubscribing = false
    @State private var showAllEpisodes = false
    @State private var subscriptionError: String?

    private var detail: PodcastShowDetail? {
        if case let .loaded(detail) = self.phase {
            detail
        } else {
            nil
        }
    }

    private var episodes: [PodcastEpisode] {
        self.detail?.episodes ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                self.header
                ArtworkDivider()
                self.episodesSection
            }
            .padding(.vertical, 24)
            .detailScrollContentInset()
            .deepColorText()
        }
        .topFade(style: .themeOnly)
        .accentBackground(from: self.show.thumbnailURL)
        .navigationTitle(self.show.title)
        .navigationDestination(isPresented: self.$showAllEpisodes) {
            AllEpisodesView(show: self.show, initialEpisodes: self.episodes, continuationToken: self.detail?.continuationToken, client: self.client)
                .navigationSwipeBackTarget(NavigationSwipeBackAction(
                    canGoBack: { self.showAllEpisodes },
                    goBack: { self.showAllEpisodes = false }
                ))
                .environment(\.playerBarNavigationAction, self.playerBarNavigationAction)
        }
        .playerBarSafeArea {
            PlayerBar()
        }
        .task {
            if self.detail == nil {
                await self.load()
            }
        }
        .alert(String(localized: "Subscription Error"), isPresented: Binding(
            get: { self.subscriptionError != nil },
            set: {
                if !$0 {
                    self.subscriptionError = nil
                }
            }
        )) {
            Button(String(localized: "OK")) { self.subscriptionError = nil }
        } message: {
            Text(self.subscriptionError ?? String(localized: "An unknown error occurred"))
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 20) {
            CachedAsyncImage(url: self.show.thumbnailURL, targetSize: CGSize(width: 180, height: 180)) { image in
                image.resizable().scaledToFill()
            }
            .frame(width: 180, height: 180)
            .clipShape(.rect(cornerRadius: 12))
            .contextMenu { FavoritesContextMenu(item: .podcastShow(self.show)) }
            VStack(alignment: .leading, spacing: 8) {
                Text(self.show.title)
                    .font(.title)
                    .fontWeight(.bold)
                if let author = self.show.author {
                    Text(author).font(.title3).foregroundStyle(.artworkSecondary)
                }
                if let description = self.show.description {
                    Text(description).foregroundStyle(.artworkSecondary).lineLimit(4)
                }
                Spacer()
                self.buttons
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if !self.episodes.isEmpty {
                Button {
                    let songs = self.episodes.map(\.playbackSong)
                    Task { await self.playerService.playQueue(songs, startingAt: 0) }
                } label: {
                    Label(String(localized: "Play Latest"), systemImage: "play.fill").font(.headline)
                }
                .compatGlassProminentButton()
            }
            if self.authService.hasPersonalAccount {
                Button {
                    Task { await self.toggleSubscription() }
                } label: {
                    if self.isSubscribing {
                        ProgressView().controlSize(.small)
                    } else if self.isSubscribed {
                        Label(String(localized: "In Library"), systemImage: "checkmark")
                    } else {
                        Label(String(localized: "Add to Library"), systemImage: "plus")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(self.isSubscribing)
                .accessibilityLabel(self.isSubscribed ? String(localized: "In Library") : String(localized: "Add to Library"))
            }
        }
    }

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(String(localized: "Episodes"))
                    .font(.title2)
                    .fontWeight(.bold)
                Spacer()
                if self.episodes.count > 5 || self.detail?.hasMore == true {
                    Button {
                        self.showAllEpisodes = true
                    } label: {
                        Text(String(localized: "Show All")).font(.subheadline).fontWeight(.medium)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.artworkSystemAccent)
                }
            }
            if case .loading = self.phase {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding()
            } else if case let .failed(error) = self.phase {
                ErrorView(error: error) { Task { await self.load() } }
            } else {
                LazyVStack(alignment: .leading, spacing: 12) {
                    PodcastEpisodeList(episodes: self.episodes, limit: 5)
                }
            }
        }
    }

    private func load() async {
        self.phase = .loading
        do {
            let detail = try await self.client.getPodcastShow(browseId: self.show.id)
            self.isSubscribed = detail.isSubscribed
            self.phase = .loaded(detail)
        } catch is CancellationError {
            return
        } catch {
            DiagnosticsLogger.api.error("Failed to load podcast show: \(error.localizedDescription)")
            self.phase = .failed(LoadingError(from: error))
        }
    }

    private func toggleSubscription() async {
        self.isSubscribing = true
        defer { self.isSubscribing = false }
        do {
            if self.isSubscribed {
                try await SongActionsHelper.unsubscribeFromPodcast(self.show, client: self.client, libraryViewModel: self.libraryViewModel)
            } else {
                try await SongActionsHelper.subscribeToPodcast(self.show, client: self.client, libraryViewModel: self.libraryViewModel)
            }
            self.isSubscribed.toggle()
        } catch {
            DiagnosticsLogger.api.error("Failed to toggle podcast subscription for \(self.show.title): \(error.localizedDescription)")
            self.subscriptionError = error.localizedDescription
        }
    }
}
