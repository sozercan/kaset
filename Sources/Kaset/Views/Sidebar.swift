import SwiftUI

struct Sidebar: View {
    let model: MainWindowModel
    @Environment(AuthService.self) private var authService
    @Environment(PlayerService.self) private var playerService
    @Environment(SidebarPinnedItemsManager.self) private var pinnedItems
    @Environment(PodcastsAvailabilityService.self) private var podcastsAvailability
    @State private var isCreatingPlaylist = false

    var body: some View {
        List {
            SidebarProfileView()
            self.rows([.search, .home])
            CollapsibleSidebarSection(section: .discover) {
                self.rows([.explore, .charts, .moodsAndGenres, .newReleases])
                if self.podcastsAvailability.availability != .unavailable {
                    self.rows([.podcasts])
                }
            }
            if self.authService.hasPersonalAccount {
                CollapsibleSidebarSection(section: .collection) {
                    self.rows([.library, .likedMusic, .history])
                }
                CollapsibleSidebarSection(section: .playlists) {
                    ForEach(self.pinnedItems.items) { item in
                        self.row(item.title, item.systemImage, route: .pinned(item))
                            .contextMenu { self.pinnedMenu(item) }
                    }
                    .onMove { self.pinnedItems.move(from: $0, to: $1) }
                } accessory: {
                    self.createPlaylistButton
                }
            }
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier(AccessibilityID.Sidebar.container)
        .sidebarSurface()
    }

    private func rows(_ items: [NavigationItem]) -> some View {
        ForEach(items) { item in
            self.row(item.displayName, item.icon, route: .item(item))
                .accessibilityIdentifier(item.accessibilityID)
        }
    }

    private func row(_ title: String, _ systemImage: String, route: MusicRoute) -> some View {
        KasetSidebarRow(title: title, systemImage: systemImage, isSelected: self.model.musicRoute == route) {
            self.model.select(route)
        }
    }

    @ViewBuilder
    private func pinnedMenu(_ item: SidebarPinnedItem) -> some View {
        Button(String(localized: "Move Up"), systemImage: "chevron.up") { self.pinnedItems.moveUp(contentId: item.contentId) }
        Button(String(localized: "Move Down"), systemImage: "chevron.down") { self.pinnedItems.moveDown(contentId: item.contentId) }
        Button(String(localized: "Move to Top"), systemImage: "arrow.up.to.line") { self.pinnedItems.moveToTop(contentId: item.contentId) }
        Button(String(localized: "Move to End"), systemImage: "arrow.down.to.line") { self.pinnedItems.moveToEnd(contentId: item.contentId) }
        Divider()
        Button(String(localized: "Remove from Sidebar"), systemImage: "sidebar.left", role: .destructive) {
            if case let .pinned(selected) = self.model.musicRoute, selected.contentId == item.contentId {
                self.model.musicRoute = nil
            }
            self.pinnedItems.remove(contentId: item.contentId)
        }
    }

    @ViewBuilder
    private var createPlaylistButton: some View {
        if self.isCreatingPlaylist {
            ProgressView()
                .controlSize(.mini)
                .frame(width: 26, height: 24)
        } else {
            Button(action: self.createPlaylist) {
                SidebarHeaderIcon(systemImage: "plus")
            }
            .buttonStyle(SidebarPressStyle())
            .disabled(!self.authService.canWrite)
            .accessibilityLabel(String(localized: "Create Playlist"))
            .help(String(localized: "Create Playlist"))
        }
    }

    private func createPlaylist() {
        guard !self.isCreatingPlaylist else { return }
        let owner = self.playerService.library.principal
        SongActionsHelper.presentCreatePlaylistDialog(
            informativeText: "Create a new playlist.",
            request: SongActionsHelper.PlaylistCreationRequest(
                client: self.model.services.client,
                videoIds: [],
                whileValid: { self.playerService.library.principal == owner }
            ),
            onWillCreate: {
                guard !self.isCreatingPlaylist else { return false }
                self.isCreatingPlaylist = true
                return true
            },
            completion: { result in
                self.isCreatingPlaylist = false
                guard self.playerService.library.principal == owner else { return }
                switch result {
                case let .success(playlist):
                    let item = SidebarPinnedItem.from(playlist)
                    self.pinnedItems.add(item)
                    self.model.select(self.pinnedItems.isPinned(item) ? .pinned(item) : .item(.library))
                case let .failure(failure):
                    SongActionsHelper.presentPlaylistCreationError(failure)
                }
            }
        )
    }
}
