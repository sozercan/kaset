import SwiftUI

@available(macOS 26.0, *)
struct PlaylistDetailHeader: View {
    let detail: TrackCollectionDetail
    let client: any YTMusicClientProtocol
    let playableTracks: [Song]
    let onPlay: () -> Void
    let onRefine: () -> Void

    @State private var isUpdatingLibrary = false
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
                Text(self.detail.collection.title)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .lineLimit(2)
                self.authorView
                Text(self.metadataText)
                    .font(.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(.artworkSecondary)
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
        CachedAsyncImage(url: self.detail.collection.thumbnailURL?.highQualityThumbnailURL, targetSize: CGSize(width: 232, height: 232)) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 40))
                        .foregroundStyle(.artworkSecondary)
                }
        }
        .frame(width: 232, height: 232)
        .clipShape(.rect(cornerRadius: 10))
        .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
    }

    @ViewBuilder
    private var authorView: some View {
        let isAlbum = self.detail.collection.album != nil
        let artists = TrackArtistSubtitle.cleaned(self.detail.collection.artists.first).map { [$0] }
            ?? TrackArtistSubtitle.unique(self.detail.tracks.flatMap(\.artists))
        let separatorStyle = isAlbum ? AnyShapeStyle(.artworkAccent) : AnyShapeStyle(.artworkSecondary)
        if !artists.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(artists.enumerated()), id: \.offset) { index, artist in
                    if artist.hasNavigableId {
                        NavigationLink(value: MusicDestination.artist(artist)) {
                            HeaderArtistLinkLabel(name: artist.name, usesAccent: isAlbum)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(artist.name).font(.largeTitle).foregroundStyle(.artworkSecondary)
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
        let kind = switch self.detail.collection {
        case .playlist: String(localized: "Playlist")
        case .album: String(localized: "Album")
        case .uploads: String(localized: "Uploads")
        }
        return ([kind, self.detail.trackCountDisplay] + [self.detail.duration].compactMap(\.self)).joined(separator: " • ")
    }

    private var isInLibrary: Bool {
        switch self.detail.collection {
        case let .playlist(playlist): self.libraryViewModel?.isInLibrary(playlistId: playlist.id) ?? false
        case let .album(album): self.libraryViewModel?.isInLibrary(albumId: album.id, targetPlaylistId: album.libraryTargetId) ?? false
        case .uploads: false
        }
    }

    private var canToggleLibrary: Bool {
        switch self.detail.collection {
        case let .playlist(playlist): playlist.supportsLibraryToggle
        case .album: true
        case .uploads: false
        }
    }

    private func actions(showsPlayTitle: Bool, showsTitles: Bool) -> some View {
        HStack(spacing: 16) {
            self.playbackActions(showsPlayTitle: showsPlayTitle, showsTitles: showsTitles)
            if self.authService.hasPersonalAccount {
                self.accountActions(showsTitles: showsTitles)
            }
            if let playlist = self.detail.collection.playlist {
                self.button(String(localized: "Refine"), "sparkles", showsTitle: showsTitles, action: self.onRefine)
                    .requiresIntelligence()
                if playlist.canDelete {
                    self.button(String(localized: "Delete Playlist"), "trash", showsTitle: showsTitles) { self.confirmDelete(playlist) }
                        .tint(.red)
                }
            }
        }
    }

    @ViewBuilder
    private func playbackActions(showsPlayTitle: Bool, showsTitles: Bool) -> some View {
        let tracks = self.playableTracks
        self.button(String(localized: "Play"), "play.fill", showsTitle: showsPlayTitle, minWidth: showsPlayTitle ? 96 : nil, isProminent: true, action: self.onPlay)
            .disabled(tracks.isEmpty)
        self.button(String(localized: "Play Next"), "text.insert", showsTitle: showsTitles) {
            self.playerService.queueEditor.insertNextInQueue(tracks)
        }
        .disabled(tracks.isEmpty)
        self.button(String(localized: "Add to Queue"), "text.append", showsTitle: showsTitles) {
            self.playerService.appendToQueue(tracks)
        }
        .disabled(tracks.isEmpty)
    }

    @ViewBuilder
    private func accountActions(showsTitles: Bool) -> some View {
        if let item = SidebarPinnedItem.from(self.detail.collection) {
            let isPinned = self.sidebarPinnedItemsManager?.isPinned(item) ?? false
            self.button(
                isPinned ? String(localized: "In Sidebar") : String(localized: "Add to Sidebar"),
                isPinned ? "checkmark.circle.fill" : "sidebar.left",
                showsTitle: showsTitles
            ) { self.sidebarPinnedItemsManager?.toggle(item) }
                .help(isPinned ? String(localized: "Remove from Sidebar") : String(localized: "Add to Sidebar"))
        }
        if self.canToggleLibrary {
            let isInLibrary = self.isInLibrary
            self.button(
                isInLibrary ? String(localized: "Added to Library") : String(localized: "Add to Library"),
                isInLibrary ? "checkmark.circle.fill" : "plus.circle",
                showsTitle: showsTitles
            ) { self.toggleLibrary(isInLibrary: isInLibrary) }
                .disabled(self.isUpdatingLibrary || self.detail.collection.album?.libraryTargetId == .some(nil))
        }
    }

    private func button(
        _ title: String,
        _ systemImage: String,
        showsTitle: Bool,
        minWidth: CGFloat? = nil,
        isProminent: Bool = false,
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
        .artworkButton(isProminent: isProminent)
        .controlSize(.large)
    }

    private func toggleLibrary(isInLibrary: Bool) {
        guard !self.isUpdatingLibrary else { return }
        self.isUpdatingLibrary = true
        let collection = self.detail.collection
        let client = self.client
        Task {
            defer { self.isUpdatingLibrary = false }
            do {
                switch collection {
                case let .playlist(playlist):
                    try await LibraryMutationActions.setPlaylist(playlist, inLibrary: !isInLibrary, client: client)
                case let .album(album):
                    guard let target = album.libraryTargetId else { return }
                    try await LibraryMutationActions.setAlbum(album, inLibrary: !isInLibrary, targetPlaylistId: target, client: client)
                case .uploads:
                    return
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

    private func confirmDelete(_ playlist: Playlist) {
        SongActionsHelper.confirmDeletePlaylist(playlist, client: self.client, playerService: self.playerService) {
            if let onPlaylistDeleted = self.onPlaylistDeleted {
                onPlaylistDeleted()
            } else {
                self.dismiss()
            }
        }
    }
}
