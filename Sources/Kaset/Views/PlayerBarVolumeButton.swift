import SwiftUI

struct PlayerBarVolumeButton: View {
    var miniPresentation: Binding<Bool>?
    @Environment(PlayerService.self) private var playerService
    @Environment(\.colorScheme) private var colorScheme
    @State private var isPresented = false
    @State private var wheel = VolumeScroll()

    var body: some View {
        let volume = self.playerService.volume
        let presentation = self.miniPresentation ?? self.$isPresented
        PlayerControlButton(
            control: PlayerControl(
                symbol: PlayerControl.volumeSymbol(volume),
                label: String(localized: "Volume"),
                value: volume.formatted(.percent.precision(.fractionLength(0)))
            ) {
                HapticService.toggle()
                if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
                    Task { await self.playerService.toggleMute() }
                    return
                }
                withAnimation(AppAnimation.quick) {
                    presentation.wrappedValue.toggle()
                }
            },
            size: self.miniPresentation == nil ? 15 : 13
        )
        .playerBarVolumeOverlay(isPresented: presentation, onScroll: self.scroll) {
            self.overlay
        }
    }

    private func scroll(_ delta: Double) {
        let current = self.playerService.volume
        let change = self.wheel.adjustment(from: current, delta: delta)
        guard change.level != current else { return }
        if change.level == 0 { self.playerService.beginVolumeAdjustment(restoring: change.restore) }
        self.playerService.setVolumeImmediately(change.level)
    }

    private var overlay: some View {
        let isDark = self.colorScheme == .dark
        return CompatGlassContainer(spacing: 0) {
            VStack(spacing: 10) {
                PlayerControlButton(control: .mute(self.playerService), size: 13)
                    .environment(\.playerControlStyle, .bar)
                PlayerBarVerticalSlider(
                    value: Binding(
                        get: { self.playerService.volume },
                        set: { self.playerService.setVolumeImmediately($0) }
                    ),
                    accessibilityIdentifier: self.miniPresentation == nil ? AccessibilityID.PlayerBar.volumeSlider : AccessibilityID.MiniPlayer.volumeSlider,
                    accessibilityLabel: String(localized: "Volume"),
                    onEditingChanged: { editing in
                        if editing { self.playerService.beginVolumeAdjustment() }
                    },
                    onValueChanged: { oldValue, newValue in
                        if (oldValue > 0 && newValue == 0) || (oldValue < 1 && newValue == 1) {
                            HapticService.sliderBoundary()
                        }
                    }
                )
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .frame(width: 46, height: 168)
            .background(isDark ? .black.opacity(0.22) : .white.opacity(0.72), in: .capsule)
            .compatGlass(interactive: true, tint: isDark ? .white.opacity(0.10) : .black.opacity(0.06), in: .capsule)
            .shadow(color: .black.opacity(isDark ? 0.36 : 0.18), radius: 14, y: 5)
        }
    }
}
