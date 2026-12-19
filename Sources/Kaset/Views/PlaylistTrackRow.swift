import SwiftUI

@available(macOS 26.0, *)
struct PlaylistTrackRow<Menu: View>: View {
    let track: Song
    let index: Int
    let isAlbum: Bool
    let subtitle: String?
    let artists: [Artist]
    var showsArtists = true
    let allowsLikeActions: Bool
    let onPlay: () -> Void
    @ViewBuilder let menu: () -> Menu

    @State private var isHovered: Bool = false
    @State private var downloadManager = DownloadManager.shared
    @Environment(PlayerService.self) private var playerService

    var body: some View {
        self.rowContent
            .background { self.playbackButton }
            .onHover { hovering in self.isHovered = hovering }
            .contextMenu { self.menu() }
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            self.indexColumn
            if !self.isAlbum {
                CachedAsyncImage(url: self.track.thumbnailURL, targetSize: CGSize(width: 40, height: 40)) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Rectangle().fill(.quaternary)
                }
                .frame(width: 40, height: 40)
                .clipShape(.rect(cornerRadius: 4))
                .allowsHitTesting(false)
            }
            self.titleColumn
            LikeButton(
                song: self.track,
                isRowHovered: self.isHovered,
                allowsActions: self.allowsLikeActions,
                isNestedInButton: false
            )
            .disabled(!self.track.isPlayable)
            .allowsHitTesting(self.allowsLikeActions && self.track.isPlayable)
            self.downloadIndicator
            Text(self.track.durationDisplay)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 45, alignment: .trailing)
                .allowsHitTesting(false)
        }
        .padding(.vertical, self.isAlbum ? 6 : 8)
        .padding(.horizontal, 4)
        .opacity(self.track.isPlayable ? 1 : 0.5)
    }

    @ViewBuilder
    private var downloadIndicator: some View {
        switch self.downloadManager.status(for: self.track.videoId) {
        case .downloaded:
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .help(String(localized: "Downloaded for offline listening"))
        case let .downloading(progress):
            ProgressView(value: progress)
                .progressViewStyle(.circular)
                .controlSize(.mini)
        case .notDownloaded, .failed:
            EmptyView()
        }
    }

    private var indexColumn: some View {
        Group {
            if self.playerService.currentTrack?.videoId == self.track.videoId {
                NowPlayingIndicator(isPlaying: self.playerService.isPlaying, size: 14)
            } else {
                Text("\(self.index + 1)")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 28, alignment: .trailing)
        .allowsHitTesting(false)
    }

    private var titleColumn: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(self.track.title)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .accessibilityHidden(true)
                if self.track.isExplicit {
                    ExplicitBadge()
                }
            }
            .allowsHitTesting(false)
            if self.showsArtists, let subtitle = self.subtitle {
                if self.artists.contains(where: \.hasNavigableId) {
                    self.artistLinksView
                } else {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var playbackButton: some View {
        Button(action: self.onPlay) {
            Color.clear
                .contentShape(Rectangle())
        }
        .buttonStyle(.interactiveRow(cornerRadius: 6, isHovered: self.isHovered && self.track.isPlayable))
        .disabled(!self.track.isPlayable)
        .accessibilityLabel(Text(verbatim: self.playbackAccessibilityLabel))
        .accessibilityHint(Text(String(localized: "Play")))
    }

    private var playbackAccessibilityLabel: String {
        guard let subtitle = self.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !subtitle.isEmpty
        else { return self.track.title }

        return "\(self.track.title), \(subtitle)"
    }

    @ViewBuilder
    private var artistLinksView: some View {
        let artists = self.artists
        HStack(spacing: 0) {
            ForEach(Array(artists.enumerated()), id: \.offset) { index, artist in
                if artist.hasNavigableId {
                    HoverUnderlineNavigationLink(
                        value: artist,
                        title: artist.name,
                        font: .system(size: 12),
                        foregroundStyle: .secondary
                    )
                } else {
                    Text(artist.name)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }

                if index < artists.count - 1 {
                    Text(verbatim: ", ")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }
            }

            Spacer(minLength: 0)
        }
    }
}
