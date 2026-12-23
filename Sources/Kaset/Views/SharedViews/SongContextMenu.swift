import SwiftUI

struct SongContextMenu: View {
    let song: Song
    var queueEntryID: UUID?
    let client: (any YTMusicClientProtocol)?
    var play: (() -> Void)?
    var libraryToggle: SongLibraryToggle?
    var showsGoToArtist = true
    var showsGoToAlbum = true
    var navigate: ContextMenuNavigate?

    @Environment(PlayerService.self) private var playerService
    @Environment(SongLikeStatusManager.self) private var likeStatusManager
    @Environment(AuthService.self) private var authService

    var body: some View {
        if let play {
            Button(action: play) {
                Label(String(localized: "Play"), systemImage: "play.fill")
            }
            Divider()
        }
        if self.authService.hasPersonalAccount {
            FavoritesContextMenu(item: .song(self.song))
            self.ratingButtons
            Divider()
        }
        Button {
            let intent = self.playerService.beginMusicPlaybackIntent()
            Task { await self.playerService.startRadio(song: self.song, queueEntryID: self.queueEntryID, intent: intent) }
        } label: {
            Label(String(localized: "Start Radio"), systemImage: "dot.radiowaves.left.and.right")
        }
        if self.authService.hasPersonalAccount {
            self.libraryButton
        }
        if let client {
            AddToPlaylistContextMenu(song: self.song, client: client)
        }
        Divider()
        ShareContextMenu.menuItem(for: .song(self.song))
        Divider()
        QueueContextMenuButtons(song: self.song, playerService: self.playerService)
        self.goToItems
    }

    @ViewBuilder
    private var ratingButtons: some View {
        let status = self.likeStatusManager.status(for: self.song) ?? .indifferent
        if status == .like {
            self.rateButton(String(localized: "Unlike"), "hand.thumbsup.fill", .indifferent)
        } else {
            self.rateButton(String(localized: "Like"), "hand.thumbsup", .like)
            if status == .dislike {
                self.rateButton(String(localized: "Remove Dislike"), "hand.thumbsdown.fill", .indifferent)
            } else {
                self.rateButton(String(localized: "Dislike"), "hand.thumbsdown", .dislike)
            }
        }
    }

    private func rateButton(_ title: String, _ systemImage: String, _ status: LikeStatus) -> some View {
        Button {
            self.likeStatusManager.enqueueRating(self.song, status: status)
        } label: {
            Label(title, systemImage: systemImage)
        }
    }

    private var libraryButton: some View {
        let isInLibrary = self.libraryToggle?.isInLibrary ?? false
        return Button {
            if let libraryToggle {
                libraryToggle.toggle()
            } else {
                self.playerService.library.addToLibrary(song: self.song)
            }
        } label: {
            Label(
                isInLibrary ? String(localized: "Remove from Library") : String(localized: "Add to Library"),
                systemImage: isInLibrary ? "minus.circle" : "plus.circle"
            )
        }
    }

    @ViewBuilder
    private var goToItems: some View {
        let artist = self.showsGoToArtist ? self.song.artists.linked : nil
        let album = self.showsGoToAlbum ? self.song.linkedAlbum : nil
        if artist != nil || album != nil {
            Divider()
        }
        if let artist, let destination = artist.destination {
            ContextMenuNavigationButton(
                value: destination,
                title: artist.artist == nil ? String(localized: "View Podcast") : String(localized: "Go to Artist"),
                systemImage: artist.artist == nil ? "mic.fill" : "person",
                navigate: self.navigate
            )
        }
        if let album {
            ContextMenuNavigationButton(
                value: .album(album),
                title: String(localized: "Go to Album"),
                systemImage: "square.stack",
                navigate: self.navigate
            )
        }
    }
}
