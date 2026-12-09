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
        HStack(spacing: 11) {
            PlayerControlButton(control: PlayerControl(symbol: "macwindow", label: String(localized: "Return to Kaset")) {
                MiniPlayerWindowController.shared.returnToMainWindowFromUserAction()
            }, size: 14)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.returnToKasetButton)
            PlayerControlButton(control: self.panelToggle, size: 14)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.panelToggleButton)
            PlayerControlButton(control: self.paneToggle(.lyrics, symbol: "quote.bubble", label: String(localized: "Lyrics")), size: 14)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.lyricsButton)
            PlayerControlButton(control: self.paneToggle(.queue, symbol: "list.bullet", label: String(localized: "Queue")), size: 14)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.queueButton)
            AirPlayButton(size: 14)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.airplayButton)
            PlayerControlButton(control: .mute(player), size: 14)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.volumeButton)
        }
        .environment(\.playerControlStyle, .glass)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(.black.opacity(0.18), in: .capsule)
        .compatGlass(interactive: true, in: .capsule)
        .overlay {
            Capsule().stroke(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.10)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.36), radius: 16, y: 6)
    }

    private func paneToggle(_ pane: MiniPlayerDetailPane, symbol: String, label: String) -> PlayerControl {
        let player = self.playerService
        let isShowing = player.miniPlayerPanel == .lyrics && self.detailPane == pane
        return PlayerControl(symbol: symbol, label: label, isActive: isShowing, isEnabled: player.currentTrack != nil) {
            if isShowing {
                player.miniPlayerPanel = .compact
            } else {
                self.detailPane = pane
                player.miniPlayerPanel = .lyrics
            }
        }
    }
}
