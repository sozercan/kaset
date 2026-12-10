import SwiftUI

struct PlayerMoreMenu: View {
    let client: (any YTMusicClientProtocol)?
    var showsGoToArtist = false
    var navigate: ContextMenuNavigate?

    @Environment(PlayerService.self) private var playerService

    var body: some View {
        Menu {
            if let track = self.playerService.currentTrack {
                SongContextMenu(
                    song: track,
                    client: self.client,
                    libraryToggle: SongLibraryToggle(
                        isInLibrary: self.playerService.currentTrackInLibrary,
                        toggle: { self.playerService.library.toggleLibraryStatus() }
                    ),
                    showsGoToArtist: self.showsGoToArtist,
                    showsGoToAlbum: false,
                    navigate: self.navigate
                )
            }
        } label: {
            PlayerControlLabel(symbol: "ellipsis", size: 12)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(String(localized: "More"))
        .accessibilityLabel(String(localized: "More"))
    }
}
