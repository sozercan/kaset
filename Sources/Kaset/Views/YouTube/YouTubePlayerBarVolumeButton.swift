import SwiftUI

struct YouTubePlayerBarVolumeButton: View {
    @Binding var showsOverlay: Bool

    @Environment(\.mainWindowScale) private var scale
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    @State private var volumeValue: Double = 1.0
    @State private var isAdjustingVolume = false

    var body: some View {
        PlayerBarIconButton(
            action: self.toggleOverlay,
            accessibilityLabel: String(localized: "Volume"),
            accessibilityValue: "\(Int(self.displayedVolume * 100))%",
            icon: {
                Image(systemName: self.volumeIcon)
                    .windowFont(size: 15, weight: .regular)
                    .frame(width: self.scale.scaled(10), height: self.scale.scaled(15))
                    .foregroundStyle(.artworkPrimary)
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .playerBarVolumeOverlay(isPresented: self.$showsOverlay, symbol: self.volumeIcon) {
            self.slider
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

    private func toggleOverlay() {
        HapticService.toggle()
        let isPresented = !self.showsOverlay
        withAnimation(AppAnimation.quick) {
            self.showsOverlay = isPresented
        }
    }
}
