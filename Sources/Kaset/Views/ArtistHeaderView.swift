import SwiftUI

struct ArtistHeaderView: View {
    let detail: ArtistDetail
    let viewModel: ArtistDetailViewModel
    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            CachedAsyncImage(url: self.detail.thumbnailURL?.highQualityThumbnailURL, targetSize: CGSize(width: 180, height: 180)) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Rectangle()
                    .fill(.quaternary)
                    .overlay { Image(systemName: "person.fill").font(.system(size: 40)).foregroundStyle(.artworkSecondary) }
            }
            .frame(width: 180, height: 180)
            .clipShape(.circle)
            VStack(alignment: .leading, spacing: 8) {
                self.labels
                Spacer()
                self.buttons
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var labels: some View {
        switch self.detail.profileKind {
        case .artist: Self.caption(String(localized: "Artist")).textCase(.uppercase)
        case .profile: Self.caption(String(localized: "Profile")).textCase(.uppercase)
        case .unknown: EmptyView()
        }
        Text(self.detail.name == "Unknown Artist" ? String(localized: "Unknown Artist") : self.detail.name)
            .font(.title)
            .fontWeight(.bold)
        if let monthlyAudience = self.detail.monthlyAudience {
            Self.caption(monthlyAudience)
        }
        if let description = self.detail.description, !description.isEmpty {
            Self.caption(description).lineLimit(3)
        }
    }

    private static func caption(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.artworkSecondary)
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if self.detail.profileKind == .artist {
                Button(String(localized: "Shuffle"), systemImage: "shuffle", action: self.shuffle)
                    .artworkButton()
                    .disabled(self.detail.songs.isEmpty && !self.detail.hasMoreSongs)
            }
            if let mixPlaylistId = self.detail.mixPlaylistId {
                Button(String(localized: "Mix"), systemImage: "play.circle") {
                    let intent = self.playerService.beginMusicPlaybackIntent()
                    Task { await self.playerService.playWithMix(playlistId: mixPlaylistId, startVideoId: nil, intent: intent) }
                }
                .artworkButton()
            }
            if self.detail.channelId != nil, self.authService.hasPersonalAccount {
                self.subscribeButton
                    .disabled(self.viewModel.isSubscribing)
            }
        }
        .controlSize(.large)
    }

    @ViewBuilder
    private var subscribeButton: some View {
        let button = Button {
            HapticService.toggle()
            Task { await self.viewModel.toggleSubscription() }
        } label: {
            if self.viewModel.isSubscribing {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 16, height: 16)
            } else {
                Text(self.subscribeTitle)
            }
        }
        .accessibilityLabel(self.subscribeTitle)
        if self.detail.isSubscribed {
            button.artworkButton()
        } else {
            button.compatGlassProminentButton()
        }
    }

    private var subscribeTitle: String {
        let base = self.detail.isSubscribed
            ? self.detail.subscribedButtonText ?? String(localized: "Subscribed")
            : self.detail.unsubscribedButtonText ?? String(localized: "Subscribe")
        guard let count = self.detail.subscriberCount, !count.isEmpty else { return base }
        return "\(base) \(count)"
    }

    private func shuffle() {
        let intent = self.playerService.beginMusicPlaybackIntent()
        Task {
            let songs = await self.viewModel.getAllSongs()
            guard !songs.isEmpty, self.playerService.acceptsMusicPlaybackIntent(intent) else { return }
            await self.playerService.playQueue(songs.shuffled(), startingAt: 0, deferringSmartShuffleFill: false, intent: intent)
        }
    }
}
