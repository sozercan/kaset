import SwiftUI

struct YouTubePlayerBarVolumeButton: View {
    @Binding var showsOverlay: Bool

    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @Environment(\.colorScheme) private var colorScheme

    @State private var volumeValue: Double = 1.0
    @State private var isAdjustingVolume = false

    var body: some View {
        PlayerBarIconButton(
            action: self.toggleOverlay,
            accessibilityLabel: String(localized: "Volume"),
            accessibilityValue: "\(Int((self.displayedVolume * 100).rounded()))%",
            icon: {
                Image(systemName: self.volumeIcon)
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 10, height: 15)
                    .foregroundStyle(.artworkPrimary)
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .playerBarVolumeOverlay(isPresented: self.$showsOverlay, onScroll: self.scroll) {
            self.overlay
        }
        .onChange(of: self.showsOverlay) { _, presented in
            if !presented {
                self.isAdjustingVolume = false
                self.volumeValue = self.youtubePlayer.volume
            }
        }
        .onChange(of: self.youtubePlayer.volume) { _, newValue in
            if !self.isAdjustingVolume {
                self.volumeValue = newValue
            }
        }
        .onAppear {
            self.volumeValue = self.youtubePlayer.volume
        }
    }

    private var overlay: some View {
        CompatGlassContainer(spacing: 0) {
            VStack(spacing: 10) {
                Image(systemName: self.volumeIcon)
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.artworkPrimary)

                self.slider
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 16)
            .frame(width: 46, height: 168)
            .background {
                Capsule()
                    .fill(self.colorScheme == .dark ? .black.opacity(0.22) : .white.opacity(0.72))
            }
            .compatGlass(interactive: true, tint: self.colorScheme == .dark ? .white.opacity(0.10) : .black.opacity(0.06), in: .capsule)
            .shadow(color: self.colorScheme == .dark ? .black.opacity(0.36) : .black.opacity(0.18), radius: 14, y: 5)
        }
    }

    private var slider: some View {
        PlayerBarVerticalSlider(
            value: self.$volumeValue,
            accessibilityIdentifier: nil,
            accessibilityLabel: String(localized: "Volume"),
            onEditingChanged: { editing in
                self.isAdjustingVolume = editing
                if !editing {
                    self.youtubePlayer.volume = self.volumeValue
                }
            },
            onValueChanged: { oldValue, newValue in
                guard self.isAdjustingVolume else { return }
                if (oldValue > 0 && newValue == 0) || (oldValue < 1 && newValue == 1) {
                    HapticService.sliderBoundary()
                }
                self.youtubePlayer.volume = newValue
            }
        )
    }

    private var volumeIcon: String {
        if self.displayedVolume == 0 {
            "speaker.slash.fill"
        } else if self.displayedVolume < 0.5 {
            "speaker.wave.1.fill"
        } else {
            "speaker.wave.2.fill"
        }
    }

    private var displayedVolume: Double {
        self.isAdjustingVolume ? self.volumeValue : self.youtubePlayer.volume
    }

    private func scroll(_ delta: Double) {
        guard !self.isAdjustingVolume else { return }
        self.youtubePlayer.volume = VolumeScroll.adjusted(self.youtubePlayer.volume, by: delta)
    }

    private func toggleOverlay() {
        HapticService.toggle()
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
            self.youtubePlayer.toggleMute()
            return
        }
        let isPresented = !self.showsOverlay
        withAnimation(AppAnimation.quick) {
            self.showsOverlay = isPresented
        }
    }
}
