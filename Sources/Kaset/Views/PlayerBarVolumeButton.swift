import SwiftUI

struct PlayerBarVolumeButton: View {
    var miniPresentation: Binding<Bool>?
    @Environment(PlayerService.self) private var playerService
    @Environment(\.colorScheme) private var colorScheme
    @State private var isPresented = false
    @State private var wheel = VolumeScroll()

    var body: some View {
        let volume = self.playerService.volume
        let receiver = self.playerService.volumeReceiverName
        let presentation = self.miniPresentation ?? self.$isPresented
        PlayerControlButton(
            control: PlayerControl(
                symbol: PlayerControl.volumeSymbol(volume),
                label: self.playerService.volumeLabel,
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
        .playerBarVolumeOverlay(
            isPresented: presentation,
            size: receiver == nil ? PlayerBarVolumeOverlayMetrics.contentSize : PlayerBarVolumeOverlayMetrics.receiverSize,
            onScroll: self.scroll
        ) {
            if let receiver {
                self.receiverOverlay(receiver)
            } else {
                self.overlay
            }
        }
    }

    private func scroll(_ delta: Double) {
        self.wheel.apply(delta, to: self.playerService)
    }

    private func receiverOverlay(_ name: String) -> some View {
        let size = PlayerBarVolumeOverlayMetrics.receiverSize
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "airplayaudio").foregroundStyle(.artworkAccent)
                    .frame(width: 34, height: 34)
                    .background(.artworkAccent.opacity(0.14), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.headline).lineLimit(1).truncationMode(.middle).help(name)
                    if name != String(localized: "AirPlay") {
                        Text("AirPlay").font(.caption).foregroundStyle(.artworkSecondary)
                    }
                }
            }
            HStack(spacing: 8) {
                PlayerControlButton(control: .mute(self.playerService), size: 13)
                Slider(value: Binding(get: { self.playerService.volume }, set: { self.playerService.setVolumeImmediately($0) }))
                    .accessibilityLabel(self.playerService.volumeLabel)
                    .accessibilityIdentifier(self.miniPresentation == nil ? AccessibilityID.PlayerBar.volumeSlider : AccessibilityID.MiniPlayer.volumeSlider)
                    .tint(PackageResourceLookup.brandAccent)
                Text(self.playerService.volume, format: .percent.precision(.fractionLength(0)))
                    .font(.caption.monospacedDigit()).frame(minWidth: 34, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14)
        .frame(width: size.width, height: size.height)
        .compatGlass(in: .rect(cornerRadius: 18))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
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
