import SwiftUI

struct FavoritesContextMenu: View {
    let item: ContextMenuItem

    @Environment(AuthService.self) private var authService
    @Environment(FavoritesManager.self) private var manager

    var body: some View {
        if self.authService.hasPersonalAccount, self.manager.canMutate, let favorite = self.item.favorite {
            let isPinned = self.manager.isPinned(contentId: favorite.contentId)
            Button {
                self.manager.toggle(favorite)
            } label: {
                Label(
                    isPinned ? "Remove from Favorites" : "Add to Favorites",
                    systemImage: isPinned ? "heart.slash" : "heart"
                )
            }
        }
    }
}
