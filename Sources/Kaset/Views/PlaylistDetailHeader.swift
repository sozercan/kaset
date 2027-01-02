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
                self.controls.padding(.top, 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                self.primaryActions(showsTitle: true)
                self.primaryActions(showsTitle: false)
            }
            .disabled(!self.hasPlayableTracks)
            .layoutPriority(1)
            PlaylistSearchPill(isEditing: self.$editingSearch, query: self.$searchQuery, matchCount: self.matchCount)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    self.queueActions(showsTitles: false).disabled(!self.hasPlayableTracks)
                    self.managementActions(showsTitles: false)
                }.fixedSize()
                if self.hasManagementActions {
                    HStack(spacing: 8) {
                        self.queueActions(showsTitles: false).disabled(!self.hasPlayableTracks)
                        self.moreMenu(includingQueue: false)
                    }.fixedSize()
                }
                self.moreMenu(includingQueue: true)
            }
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

    private var hasManagementActions: Bool {
        (self.authService.hasPersonalAccount && (SidebarPinnedItem.from(self.detail) != nil || self.detail.supportsLibraryToggle))
            || (!self.detail.isAlbum && !self.detail.isUploadedSongs && (self.detail.canDelete || FoundationModelsService.shared.isAvailable))
    }

    private func moreMenu(includingQueue: Bool) -> some View {
        Menu {
            if includingQueue {
                self.queueActions(showsTitles: true).disabled(!self.hasPlayableTracks)
                if self.hasManagementActions { Divider() }
            }
            self.managementActions(showsTitles: true)
        } label: {
            Image(systemName: "ellipsis")
                .accessibilityLabel(String(localized: "More"))
                .frame(minHeight: Self.iconHeight)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .artworkButton()
        .controlSize(.large)
        .fixedSize()
        .help(String(localized: "More"))
    }

    @ViewBuilder
    private func managementActions(showsTitles: Bool) -> some View {
        if self.authService.hasPersonalAccount {
            self.accountActions(showsTitles: showsTitles)
        }
        if !self.detail.isAlbum, !self.detail.isUploadedSongs {
            self.button(String(localized: "Refine"), "sparkles", showsTitle: showsTitles, action: self.onRefine)
                .requiresIntelligence()
            if self.detail.canDelete {
                self.button(String(localized: "Delete Playlist"), "trash", showsTitle: showsTitles, role: .destructive, action: self.confirmDelete)
            }
        }
    }

    private func primaryActions(showsTitle: Bool) -> some View {
        HStack(spacing: 8) {
            self.button(String(localized: "Play"), "play.fill", showsTitle: showsTitle, minWidth: 82, isProminent: true, action: self.onPlay)
            self.button(String(localized: "Shuffle"), "shuffle", showsTitle: showsTitle, minWidth: 82, action: self.onShuffle)
        }
        .fixedSize()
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
                isPinned ? (showsTitles ? "checkmark.circle.fill" : "pin.fill") : "sidebar.left",
                showsTitle: showsTitles,
                help: isPinned ? String(localized: "Remove from Sidebar") : nil
            ) { self.sidebarPinnedItemsManager?.toggle(item) }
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

@available(macOS 26.0, *)
private extension PlaylistDetailHeader {
    static let iconHeight: CGFloat = 16

    func button(
        _ title: String,
        _ systemImage: String,
        showsTitle: Bool,
        minWidth: CGFloat? = nil,
        isProminent: Bool = false,
        role: ButtonRole? = nil,
        help: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            Group {
                if showsTitle {
                    Label(title, systemImage: systemImage)
                } else {
                    Image(systemName: systemImage)
                        .accessibilityLabel(title)
                        .frame(minHeight: Self.iconHeight)
                }
            }
            .frame(minWidth: showsTitle ? minWidth : nil)
        }
        .artworkButton(isProminent: isProminent)
        .controlSize(.large)
        .help(help ?? title)
    }
}
