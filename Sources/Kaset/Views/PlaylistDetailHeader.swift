import SwiftUI

@available(macOS 26.0, *)
struct PlaylistDetailHeader: View {
    let playlist: Playlist
    let detail: PlaylistDetail
    let client: any YTMusicClientProtocol
    let playableTracks: [Song]
    let onPlay: () -> Void
    let onRefine: () -> Void

    @State private var isUpdatingLibrary = false
    @State private var downloadManager = DownloadManager.shared
    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService
    @Environment(SidebarPinnedItemsManager.self) private var sidebarPinnedItemsManager: SidebarPinnedItemsManager?
    @Environment(\.libraryViewModel) private var libraryViewModel: LibraryViewModel?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.onPlaylistDeleted) private var onPlaylistDeleted

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            self.artwork
            VStack(alignment: .leading, spacing: 0) {
                Text(self.detail.title)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .lineLimit(2)
                self.authorView
                Text(self.metadataText)
                    .font(.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                ViewThatFits(in: .horizontal) {
                    self.actions(showsPlayTitle: true, showsTitles: true)
                        .fixedSize(horizontal: true, vertical: false)
                    self.actions(showsPlayTitle: true, showsTitles: false)
                        .fixedSize(horizontal: true, vertical: false)
                    self.actions(showsPlayTitle: false, showsTitles: false)
                }
                .padding(.top, 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var artwork: some View {
        CachedAsyncImage(url: self.detail.thumbnailURL?.highQualityThumbnailURL, targetSize: CGSize(width: 232, height: 232)) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                }
        }
        .frame(width: 232, height: 232)
        .clipShape(.rect(cornerRadius: 10))
        .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
    }

    @ViewBuilder
    private var authorView: some View {
        let artists = TrackArtistSubtitle.cleaned(self.detail.author).map { [$0] }
            ?? TrackArtistSubtitle.unique(self.detail.tracks.flatMap(\.artists))
        let separatorStyle = self.detail.isAlbum ? AnyShapeStyle(PackageResourceLookup.brandAccent) : AnyShapeStyle(.secondary)
        if !artists.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(artists.enumerated()), id: \.offset) { index, artist in
                    if artist.hasNavigableId {
                        NavigationLink(value: artist) {
                            HeaderArtistLinkLabel(name: artist.name, usesAccent: self.detail.isAlbum)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(artist.name).font(.largeTitle).foregroundStyle(.secondary)
                    }
                    if index < artists.count - 1 {
                        Text(verbatim: ", ").font(.largeTitle).foregroundStyle(separatorStyle)
                    }
                }
            }
            .lineLimit(1)
        }
    }

    private var metadataText: String {
        let kind = self.detail.isUploadedSongs
            ? String(localized: "Uploads")
            : self.detail.isAlbum ? String(localized: "Album") : String(localized: "Playlist")
        return ([kind, self.detail.trackCountDisplay] + [self.detail.duration].compactMap(\.self)).joined(separator: " • ")
    }

    private var isInLibrary: Bool {
        guard self.detail.isAlbum else { return self.libraryViewModel?.isInLibrary(playlistId: self.playlist.id) ?? false }
        return self.libraryViewModel?.isInLibrary(albumId: self.playlist.id, targetPlaylistId: self.detail.libraryTargetId) ?? false
    }

    private func actions(showsPlayTitle: Bool, showsTitles: Bool) -> some View {
        HStack(spacing: 16) {
            self.playbackActions(showsPlayTitle: showsPlayTitle, showsTitles: showsTitles)
            if self.authService.hasPersonalAccount {
                self.accountActions(showsTitles: showsTitles)
            }
            if !self.detail.isAlbum, !self.detail.isUploadedSongs {
                self.button(String(localized: "Refine"), "sparkles", showsTitle: showsTitles, action: self.onRefine)
                    .requiresIntelligence()
                if self.detail.canDelete {
                    self.button(String(localized: "Delete Playlist"), "trash", showsTitle: showsTitles, action: self.confirmDelete)
                        .tint(.red)
                }
            }
        }
    }

    @ViewBuilder
    private func playbackActions(showsPlayTitle: Bool, showsTitles: Bool) -> some View {
        let tracks = self.playableTracks
        self.button(String(localized: "Play"), "play.fill", showsTitle: showsPlayTitle, minWidth: showsPlayTitle ? 96 : nil, action: self.onPlay)
            .disabled(tracks.isEmpty)
        self.button(String(localized: "Play Next"), "text.insert", showsTitle: showsTitles) {
            self.playerService.queueEditor.insertNextInQueue(tracks)
        }
        .disabled(tracks.isEmpty)
        self.button(String(localized: "Add to Queue"), "text.append", showsTitle: showsTitles) {
            self.playerService.appendToQueue(tracks)
        }
        .disabled(tracks.isEmpty)
        self.downloadButton(tracks: tracks, showsTitles: showsTitles)
    }

    @ViewBuilder
    private func downloadButton(tracks: [Song], showsTitles: Bool) -> some View {
        let allDownloaded = !tracks.isEmpty && tracks.allSatisfy { self.downloadManager.isDownloaded($0.videoId) }
        let anyDownloading = tracks.contains { self.downloadManager.status(for: $0.videoId).isDownloading }
        if allDownloaded {
            self.button(String(localized: "Downloaded"), "arrow.down.circle.fill", showsTitle: showsTitles) {
                for track in tracks {
                    self.downloadManager.removeDownload(videoId: track.videoId)
                }
            }
            .help(String(localized: "Remove downloaded tracks"))
        } else if anyDownloading {
            self.button(String(localized: "Cancel Download"), "xmark.circle", showsTitle: showsTitles) {
                for track in tracks {
                    self.downloadManager.cancelDownload(videoId: track.videoId)
                }
            }
            .help(String(localized: "Cancel active downloads"))
        } else {
            self.button(String(localized: "Download"), "arrow.down.circle", showsTitle: showsTitles) {
                self.downloadManager.download(songs: tracks)
            }
            .disabled(tracks.isEmpty)
            .help(String(localized: "Download for offline listening"))
        }
    }

    @ViewBuilder
    private func accountActions(showsTitles: Bool) -> some View {
        if let item = SidebarPinnedItem.from(self.detail) {
            let isPinned = self.sidebarPinnedItemsManager?.isPinned(item) ?? false
            self.button(
                isPinned ? String(localized: "In Sidebar") : String(localized: "Add to Sidebar"),
                isPinned ? "checkmark.circle.fill" : "sidebar.left",
                showsTitle: showsTitles
            ) { self.sidebarPinnedItemsManager?.toggle(item) }
                .help(isPinned ? String(localized: "Remove from Sidebar") : String(localized: "Add to Sidebar"))
        }
        if self.detail.supportsLibraryToggle {
            let isInLibrary = self.isInLibrary
            self.button(
                isInLibrary ? String(localized: "Added to Library") : String(localized: "Add to Library"),
                isInLibrary ? "checkmark.circle.fill" : "plus.circle",
                showsTitle: showsTitles
            ) { self.toggleLibrary(isInLibrary: isInLibrary) }
                .disabled(self.isUpdatingLibrary || (self.detail.isAlbum && self.detail.libraryTargetId == nil))
        }
    }

    private func button(
        _ title: String,
        _ systemImage: String,
        showsTitle: Bool,
        minWidth: CGFloat? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Group {
                if showsTitle {
                    Label(title, systemImage: systemImage)
                } else {
                    Image(systemName: systemImage).accessibilityLabel(title)
                }
            }
            .frame(minWidth: minWidth)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private func toggleLibrary(isInLibrary: Bool) {
        guard !self.isUpdatingLibrary else { return }
        self.isUpdatingLibrary = true
        let detail = self.detail
        let playlist = self.playlist
        let client = self.client
        Task {
            defer { self.isUpdatingLibrary = false }
            do {
                if detail.isAlbum, let target = detail.libraryTargetId {
                    let album = PlaylistDetailView.fallbackAlbum(detail)
                    try await LibraryMutationActions.setAlbum(album, inLibrary: !isInLibrary, targetPlaylistId: target, client: client)
                } else if !detail.isAlbum {
                    try await LibraryMutationActions.setPlaylist(playlist, inLibrary: !isInLibrary, client: client)
                }
                HapticService.success()
            } catch is CancellationError {
                return
            } catch {
                DiagnosticsLogger.api.error("Failed to update library status: \(error.localizedDescription)")
                HapticService.error()
            }
        }
    }

    private func confirmDelete() {
        let playlist = Playlist(
            id: self.detail.id,
            title: self.detail.title,
            description: self.detail.description,
            thumbnailURL: self.detail.thumbnailURL,
            trackCount: self.detail.trackCount,
            author: self.detail.author,
            canDelete: self.detail.canDelete
        )
        SongActionsHelper.confirmDeletePlaylist(playlist, client: self.client, playerService: self.playerService) {
            if let onPlaylistDeleted = self.onPlaylistDeleted {
                onPlaylistDeleted()
            } else {
                self.dismiss()
            }
        }
    }
}
