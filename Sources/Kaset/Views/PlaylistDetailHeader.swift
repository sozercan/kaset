import SwiftUI

@available(macOS 26.0, *)
struct PlaylistDetailHeader: View {
    let playlist: Playlist
    let detail: PlaylistDetail
    let client: any YTMusicClientProtocol
    let hasPlayableTracks: Bool
    let playableTracks: () -> [Song]
    let onPlay: () -> Void
    let onShuffle: () -> Void
    let onRefine: () -> Void
    let matchCount: Int?
    @Binding var editingSearch: Bool
    @Binding var searchQuery: String

    @State private var isUpdatingLibrary = false
    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService
    @Environment(SidebarPinnedItemsManager.self) private var sidebarPinnedItemsManager: SidebarPinnedItemsManager?
    @Environment(\.libraryViewModel) private var libraryViewModel: LibraryViewModel?
    @Environment(\.navigationSwipeBackAction) private var navigation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.onPlaylistDeleted) private var onPlaylistDeleted

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            self.artwork
            VStack(alignment: .leading, spacing: 0) {
                Text(self.detail.displayTitle(for: self.playlist))
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .lineLimit(2)
                self.authorView
                Text(self.metadataText)
                    .font(.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(.artworkSecondary)
                    .padding(.top, 6)
                HStack(spacing: 12) {
                    ViewThatFits(in: .horizontal) {
                        self.actions(showsPlayTitle: true, showsTitles: true).fixedSize()
                        self.actions(showsPlayTitle: true, showsTitles: false).fixedSize()
                        self.actions(showsPlayTitle: false, showsTitles: false).fixedSize()
                        self.compactActions
                    }
                    PlaylistSearchPill(isEditing: self.$editingSearch, query: self.$searchQuery, matchCount: self.matchCount)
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
                        .foregroundStyle(.artworkSecondary)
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
        let separatorStyle = self.detail.isAlbum ? AnyShapeStyle(.artworkAccent) : AnyShapeStyle(.artworkSecondary)
        if !artists.isEmpty {
            HStack(spacing: 0) {
                ForEach(artists.enumerated(), id: \.offset) { index, artist in
                    if artist.hasNavigableId {
                        NavigationLink(value: artist) {
                            HeaderArtistLinkLabel(name: artist.name, usesAccent: self.detail.isAlbum)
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
        HStack(spacing: 12) {
            self.primaryActions(showsPlayTitle: showsPlayTitle)
                .disabled(!self.hasPlayableTracks)
            self.secondaryActions(showsTitles: showsTitles)
        }
    }

    private var compactActions: some View {
        HStack(spacing: 8) {
            self.primaryActions(showsPlayTitle: false)
                .disabled(!self.hasPlayableTracks)
            Menu {
                self.secondaryActions(showsTitles: true)
            } label: {
                Label(String(localized: "More"), systemImage: "ellipsis")
            }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .controlSize(.large)
        }
        .fixedSize()
    }

    @ViewBuilder
    private func secondaryActions(showsTitles: Bool) -> some View {
        self.queueActions(showsTitles: showsTitles)
            .disabled(!self.hasPlayableTracks)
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

    @ViewBuilder
    private func primaryActions(showsPlayTitle: Bool) -> some View {
        self.button(String(localized: "Play"), "play.fill", showsTitle: showsPlayTitle, minWidth: showsPlayTitle ? 96 : nil, isProminent: true, action: self.onPlay)
        if !self.detail.isAlbum {
            self.button(String(localized: "Shuffle"), "shuffle", showsTitle: showsPlayTitle, action: self.onShuffle)
        }
    }

    @ViewBuilder
    private func queueActions(showsTitles: Bool) -> some View {
        self.button(String(localized: "Play Next"), "text.insert", showsTitle: showsTitles) {
            self.playerService.queueEditor.insertNextInQueue(self.playableTracks())
        }
        self.button(String(localized: "Add to Queue"), "text.append", showsTitle: showsTitles) {
            self.playerService.appendToQueue(self.playableTracks())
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
        SongActionsHelper.confirmDeletePlaylist(playlist, client: self.client, playerService: self.playerService, onConfirm: {
            if let onPlaylistDeleted = self.onPlaylistDeleted {
                onPlaylistDeleted()
            } else if let discard = self.navigation?.discardCurrent, self.navigation?.canGoBack() == true {
                discard()
            } else {
                self.dismiss()
            }
        })
    }
}
