import SwiftUI
import UniformTypeIdentifiers

struct FavoritesSection: View {
    @Environment(PlayerService.self) private var playerService
    @Environment(FavoritesManager.self) private var favoritesManager
    @State private var draggedItem: FavoriteItem?

    var onNavigate: ContextMenuNavigate?

    var contentInset: CGFloat = 0

    var body: some View {
        CarouselShelfSection(
            accessibilityLabel: String(localized: "Favorites"),
            items: self.favoritesManager.items,
            showsControls: self.draggedItem == nil,
            contentInset: self.contentInset
        ) {
            Text(String(localized: "Favorites"))
                .font(.title2)
                .fontWeight(.bold)
        } itemContent: { item in
            FavoriteItemCard(
                item: item,
                onTap: { self.handleTap(item) }
            )
            .draggable(item) {
                self.dragPreview(for: item)
            }
            .dropDestination(for: FavoriteItem.self) { droppedItems, _ in
                defer { self.draggedItem = nil }
                return self.handleDrop(droppedItems, on: item)
            }
            .contextMenu {
                self.contextMenu(for: item)
            }
        }
    }

    private func dragPreview(for item: FavoriteItem) -> some View {
        FavoriteItemCard(item: item, onTap: { self.handleTap(item) })
            .opacity(0.8)
            .onAppear {
                self.draggedItem = item
            }
            .onDisappear {
                if self.draggedItem == item {
                    self.draggedItem = nil
                }
            }
    }

    private func handleTap(_ item: FavoriteItem) {
        switch item.itemType {
        case let .song(song):
            Task { await self.playerService.playWithRadio(song: song) }
        case let .album(album):
            self.onNavigate?(.album(album))
        case let .playlist(playlist):
            self.onNavigate?(.playlist(playlist))
        case let .artist(artist):
            self.onNavigate?(.artist(artist))
        case let .podcastShow(show):
            self.onNavigate?(.podcast(show))
        }
    }

    private func handleDrop(_ droppedItems: [FavoriteItem], on target: FavoriteItem) -> Bool {
        guard self.favoritesManager.canMutate,
              let droppedItem = droppedItems.first,
              let sourceIndex = favoritesManager.items.firstIndex(where: { $0.contentId == droppedItem.contentId }),
              let targetIndex = favoritesManager.items.firstIndex(where: { $0.contentId == target.contentId }),
              sourceIndex != targetIndex
        else {
            return false
        }

        let destinationIndex = sourceIndex < targetIndex ? targetIndex + 1 : targetIndex
        self.favoritesManager.move(from: IndexSet(integer: sourceIndex), to: destinationIndex)
        return true
    }

    @ViewBuilder
    private func contextMenu(for item: FavoriteItem) -> some View {
        ItemContextMenu(
            item: item,
            client: self.playerService.ytMusicClient,
            play: { self.handleTap(item) },
            navigate: self.onNavigate
        )

        if self.favoritesManager.canMutate {
            Divider()

            Button {
                self.favoritesManager.moveToTop(contentId: item.contentId)
            } label: {
                Label(String(localized: "Move to Top"), systemImage: "arrow.up.to.line")
            }

            Button {
                self.favoritesManager.moveToEnd(contentId: item.contentId)
            } label: {
                Label(String(localized: "Move to End"), systemImage: "arrow.down.to.line")
            }
        }
    }
}
