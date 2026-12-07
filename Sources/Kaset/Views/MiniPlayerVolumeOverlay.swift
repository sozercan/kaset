import SwiftUI

@MainActor
enum MiniPlayerVolumeControl {
    static func showsCommandPill(
        isHovering: Bool,
        panel: PlayerService.MiniPlayerPanel,
        isVolumeOverlayPresented: Bool
    ) -> Bool {
        isHovering || panel == .expanded || isVolumeOverlayPresented
    }

    static func displayedVolume(isAdjusting: Bool, sliderValue: Double, playerVolume: Double) -> Double {
        isAdjusting ? sliderValue : playerVolume
    }

    static func iconName(volume: Double) -> String {
        if volume == 0 {
            "speaker.slash.fill"
        } else if volume < 0.5 {
            "speaker.wave.1.fill"
        } else {
            "speaker.wave.2.fill"
        }
    }

    static func accessibilityValue(volume: Double) -> String {
        "\(Int(min(max(0, volume), 1) * 100))%"
    }

    static func muteLabel(isMuted: Bool) -> String {
        isMuted ? String(localized: "Unmute") : String(localized: "Mute")
    }

    static func reachesBoundary(from oldValue: Double, to newValue: Double) -> Bool {
        (oldValue > 0 && newValue == 0) || (oldValue < 1 && newValue == 1)
    }

    static func editingChanged(_ isEditing: Bool, sliderValue: Double, playerService: PlayerService) {
        if isEditing {
            if playerService.volume > 0 {
                playerService.rememberVolumeBeforeMute(playerService.volume)
            }
        } else {
            playerService.setVolumeImmediately(sliderValue)
        }
    }
}

struct MiniPlayerVolumeOverlay: View {
    let playerService: PlayerService
    @Binding var volumeValue: Double
    @Binding var isAdjustingVolume: Bool

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            VStack(spacing: 8) {
                self.muteButton

                PlayerBarVerticalSlider(
                    value: self.$volumeValue,
                    accent: PackageResourceLookup.brandAccent,
                    accessibilityIdentifier: AccessibilityID.MiniPlayer.volumeSlider,
                    accessibilityLabel: String(localized: "Volume"),
                    onEditingChanged: { isEditing in
                        self.isAdjustingVolume = isEditing
                        MiniPlayerVolumeControl.editingChanged(
                            isEditing,
                            sliderValue: self.volumeValue,
                            playerService: self.playerService
                        )
                    },
                    onValueChanged: { oldValue, newValue in
                        if MiniPlayerVolumeControl.reachesBoundary(from: oldValue, to: newValue) {
                            HapticService.sliderBoundary()
                        }
                        self.playerService.setVolumeImmediately(newValue)
                    }
                )
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .frame(
                width: PlayerBarVolumeOverlayMetrics.contentSize.width,
                height: PlayerBarVolumeOverlayMetrics.contentSize.height
            )
            .background(.black.opacity(0.50), in: .capsule)
            .compatGlass(interactive: true, tint: .white.opacity(0.10), in: .capsule)
            .overlay {
                Capsule()
                    .stroke(
                        LinearGradient(
                            colors: [
                                .white.opacity(0.42),
                                .white.opacity(0.10),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: .black.opacity(0.36), radius: 14, y: 5)
        }
        .environment(\.colorScheme, .dark)
    }

    private var muteButton: some View {
        let label = MiniPlayerVolumeControl.muteLabel(isMuted: self.playerService.isMuted)

        return Button {
            HapticService.toggle()
            Task { await self.playerService.toggleMute() }
        } label: {
            MiniPlayerGlassIconLabel(
                systemName: MiniPlayerVolumeControl.iconName(volume: self.displayedVolume),
                isActive: self.playerService.isMuted,
                size: 22,
                fontSize: 12
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }

    private var displayedVolume: Double {
        MiniPlayerVolumeControl.displayedVolume(
            isAdjusting: self.isAdjustingVolume,
            sliderValue: self.volumeValue,
            playerVolume: self.playerService.volume
        )
    }
}
