import SwiftUI

enum MiniPlayerDetailPane {
    case lyrics
    case queue
}

struct MiniPlayerCommandPill: View {
    @Binding var detailPane: MiniPlayerDetailPane
    let panelToggle: PlayerControl

    @Environment(PlayerService.self) private var playerService

    var body: some View {
        let player = self.playerService
        HStack(spacing: 2) {
            PlayerControlButton(control: self.panelToggle, size: 13)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.panelToggleButton)
            PlayerControlButton(control: self.paneToggle(.lyrics, symbol: "quote.bubble", label: String(localized: "Lyrics")), size: 13)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.lyricsButton)
            PlayerControlButton(control: self.paneToggle(.queue, symbol: "list.bullet", label: String(localized: "Queue")), size: 13)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.queueButton)
            AirPlayButton(size: 13)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.airplayButton)
            PlayerControlButton(control: self.muteToggle, size: 13)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.volumeButton)
        }
        .environment(\.playerControlStyle, .flat)
        .padding(3)
        .background(.black.opacity(0.28), in: .capsule)
        .compatGlass(in: .capsule)
        .overlay {
            Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
    }

    private var muteToggle: PlayerControl {
        var control = PlayerControl.mute(self.playerService)
        control.isActive = false
        return control
    }

    private func paneToggle(_ pane: MiniPlayerDetailPane, symbol: String, label: String) -> PlayerControl {
        let player = self.playerService
        let isShowing = player.miniPlayerPanel == .lyrics && self.detailPane == pane
        let shownSymbol = isShowing && pane == .lyrics ? "\(symbol).fill" : symbol
        return PlayerControl(symbol: shownSymbol, label: label, isActive: isShowing, isEnabled: player.currentTrack != nil) {
            if isShowing {
                player.miniPlayerPanel = .compact
            } else {
                self.detailPane = pane
                player.miniPlayerPanel = .lyrics
            }
        }
    }
}
