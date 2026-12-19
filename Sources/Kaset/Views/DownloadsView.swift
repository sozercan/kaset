import AppKit
import SwiftUI

struct DownloadsView: View {
    let client: any YTMusicClientProtocol

    @Environment(PlayerService.self) private var playerService
    @State private var downloadManager = DownloadManager.shared
    @State private var navigationPath = NavigationPath()
    @State private var searchText = ""
    @State private var confirmRemoveAll = false

    private var filteredTracks: [DownloadedTrack] {
        let query = self.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return self.downloadManager.downloadedTracks }
        return self.downloadManager.downloadedTracks.filter { track in
            track.song.title.localizedCaseInsensitiveContains(query)
                || track.song.artistsDisplay.localizedCaseInsensitiveContains(query)
                || (track.song.album?.title.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        NavigationStack(path: self.$navigationPath) {
            self.content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .localizedNavigationTitle("Downloads")
                .navigationDestinations(client: self.client)
                .playerBarMusicNavigation(path: self.$navigationPath)
        }
        .playerBarMusicNavigation(path: self.$navigationPath)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PlayerBar()
                .playerBarMusicNavigation(path: self.$navigationPath)
        }
        .popsNavigationStackOnSidebarReselect(path: self.$navigationPath, for: .downloads)
        .navigationSwipeBack(path: self.$navigationPath)
        .alert(String(localized: "Remove All Downloads?"), isPresented: self.$confirmRemoveAll) {
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Remove All"), role: .destructive) {
                self.downloadManager.removeAllDownloads()
            }
        } message: {
            Text(String(localized: "This will delete all downloaded audio files from your Mac. You can re-download them anytime."))
        }
    }

    @ViewBuilder
    private var content: some View {
        let hasActive = !self.downloadManager.activeDownloads.isEmpty
        let hasFailed = !self.downloadManager.failedDownloads.isEmpty
        let hasTracks = !self.downloadManager.downloadedTracks.isEmpty

        if !hasActive, !hasFailed, !hasTracks {
            self.emptyState
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if hasTracks {
                        self.headerSection
                    }
                    if hasActive {
                        self.activeDownloadsSection
                    }
                    if hasFailed {
                        self.failedDownloadsSection
                    }
                    if hasTracks {
                        self.tracksSection
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .detailScrollContentInset()
            }
            .searchable(text: self.$searchText, prompt: String(localized: "Filter downloads"))
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(String(localized: "No Downloaded Music"), systemImage: "arrow.down.circle")
        } description: {
            Text(String(localized: "Download songs, albums, or playlists to listen offline even without an internet connection."))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "Offline Library"))
                    .font(.title2.bold())
                let count = self.downloadManager.downloadedTracks.count
                let trackLabel = count == 1
                    ? String(localized: "1 song")
                    : String(localized: "\(count) songs")
                Text("\(trackLabel) • \(self.downloadManager.formattedTotalStorage)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                let songs = self.filteredTracks.map(\.song)
                guard !songs.isEmpty else { return }
                Task { await self.playerService.playQueue(songs, startingAt: 0) }
            } label: {
                Label(String(localized: "Play"), systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .disabled(self.filteredTracks.isEmpty)

            Button {
                let songs = self.filteredTracks.map(\.song).shuffled()
                guard !songs.isEmpty else { return }
                Task { await self.playerService.playQueue(songs, startingAt: 0) }
            } label: {
                Label(String(localized: "Shuffle"), systemImage: "shuffle")
            }
            .buttonStyle(.bordered)
            .disabled(self.filteredTracks.isEmpty)

            Button(role: .destructive) {
                self.confirmRemoveAll = true
            } label: {
                Label(String(localized: "Remove All"), systemImage: "trash")
            }
            .buttonStyle(.bordered)
        }
    }

    private var activeDownloadsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Downloading"))
                .font(.headline)
            ForEach(self.downloadManager.sortedActiveDownloads) { item in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.song.title)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        if !item.song.artistsDisplay.isEmpty {
                            Text(item.song.artistsDisplay)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        ProgressView(value: item.progress)
                            .progressViewStyle(.linear)
                    }
                    Text("\(Int(item.progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                    Button {
                        self.downloadManager.cancelDownload(videoId: item.song.videoId)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Cancel Download"))
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 8))
            }
        }
    }

    private var failedDownloadsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Failed Downloads"))
                .font(.headline)
            ForEach(self.downloadManager.sortedFailedDownloads) { item in
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.song.title)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Text(item.message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(String(localized: "Retry")) {
                        self.downloadManager.download(song: item.song)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button {
                        self.downloadManager.clearFailure(videoId: item.song.videoId)
                    } label: {
                        Image(systemName: "xmark")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 8))
            }
        }
    }

    private var tracksSection: some View {
        LazyVStack(spacing: 2) {
            let tracks = self.filteredTracks
            if tracks.isEmpty {
                Text(String(localized: "No matching downloads"))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 24)
            } else {
                let songs = tracks.map(\.song)
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    DownloadedTrackRow(
                        track: track,
                        isCurrentTrack: self.playerService.currentTrack?.videoId == track.song.videoId,
                        isPlaying: self.playerService.isPlaying,
                        localArtworkURL: self.downloadManager.localArtworkURL(for: track.song.videoId),
                        onPlay: {
                            Task { await self.playerService.playQueue(songs, startingAt: index) }
                        },
                        onRemove: {
                            self.downloadManager.removeDownload(videoId: track.song.videoId)
                        }
                    )
                    .contextMenu {
                        SongContextMenu(
                            song: track.song,
                            client: self.client,
                            play: { Task { await self.playerService.playQueue(songs, startingAt: index) } },
                            navigate: { self.navigationPath.append($0) }
                        )
                    }
                }
            }
        }
    }
}

private struct DownloadedTrackRow: View {
    let track: DownloadedTrack
    let isCurrentTrack: Bool
    let isPlaying: Bool
    let localArtworkURL: URL?
    let onPlay: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            self.artwork
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(self.track.song.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(self.isCurrentTrack ? Color.accentColor : .primary)
                        .lineLimit(1)
                    if self.track.song.isExplicit {
                        ExplicitBadge()
                    }
                }
                if !self.track.song.artistsDisplay.isEmpty {
                    Text(self.track.song.artistsDisplay)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let albumTitle = self.track.song.album?.title, !albumTitle.isEmpty {
                Text(albumTitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 180, alignment: .leading)
            }

            Text(self.track.formattedFileSize)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 64, alignment: .trailing)

            Text(self.track.song.durationDisplay)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 45, alignment: .trailing)

            if self.isHovered {
                Button(role: .destructive, action: self.onRemove) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Remove Download"))
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(
            self.isHovered ? AnyShapeStyle(.quaternary.opacity(0.5)) : AnyShapeStyle(.clear),
            in: .rect(cornerRadius: 8)
        )
        .contentShape(.rect)
        .onTapGesture(perform: self.onPlay)
        .onHover { hovering in
            self.isHovered = hovering
        }
    }

    private var artwork: some View {
        ZStack {
            if let localArtworkURL, let nsImage = NSImage(contentsOf: localArtworkURL) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
            } else {
                CachedAsyncImage(url: self.track.song.thumbnailURL, targetSize: CGSize(width: 40, height: 40)) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Rectangle().fill(.quaternary)
                }
            }
            if self.isCurrentTrack {
                Color.black.opacity(0.45)
                NowPlayingIndicator(isPlaying: self.isPlaying, size: 14)
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(.rect(cornerRadius: 5))
    }
}
