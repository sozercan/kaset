import SwiftUI

struct YouTubePlayerBarOptionButtons: View {
    let showsWatchLater: Bool
    let showsFloatOnTop: Bool

    @Environment(\.mainWindowScale) private var scale
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    @State private var settings = SettingsManager.shared
    @State private var airPlayAnchor = AirPlayPickerAnchor()

    var body: some View {
        HStack(spacing: self.scale.scaled(6)) {
            if self.isVisible(.fullView) {
                self.fullViewButton
            }
            if self.showsWatchLater {
                self.watchLaterButton
            }
            if self.isVisible(.airPlay) {
                self.airPlayButton
            }
            if self.isVisible(.captions) {
                YouTubePlayerBarCaptionsMenu()
            }
            if self.isVisible(.playbackSpeed) {
                YouTubePlayerBarPlaybackRateMenu()
            }
            if self.isVisible(.videoSettings) {
                YouTubePlayerBarVideoSettingsMenu()
            }
            if self.showsFloatOnTop {
                YouTubePlayerBarFloatOnTopButton()
            }
            if self.isVisible(.pictureInPicture) {
                self.pictureInPictureButton
            }
        }
        .padding(.trailing, self.scale.scaled(12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }

    private func isVisible(_ control: YouTubePlayerBarControl) -> Bool {
        !self.settings.hiddenYouTubePlayerBarControls.contains(control)
    }

    private var fullViewButton: some View {
        PlayerBarIconButton(
            action: {
                HapticService.toggle()
                YouTubeVideoWindowController.shared.toggleFullView(for: self.youtubePlayer)
            },
            accessibilityID: AccessibilityID.YouTubeContent.watchFullView,
            accessibilityLabel: self.youtubePlayer.isWindowFullscreen
                ? String(localized: "Exit full view")
                : String(localized: "Full view"),
            icon: {
                Image(
                    systemName: self.youtubePlayer.isWindowFullscreen
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right"
                )
                .windowFont(size: 15, weight: .regular)
                .frame(width: self.scale.scaled(16), height: self.scale.scaled(16))
                .foregroundStyle(.artworkPrimary)
            }
        )
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var watchLaterButton: some View {
        PlayerBarIconButton(
            action: {
                Task {
                    await self.youtubePlayer.options.toggleWatchLater()
                }
            },
            isSelected: self.youtubePlayer.options.isInWatchLater,
            accessibilityID: AccessibilityID.YouTubeContent.watchLaterButton,
            accessibilityLabel: String(localized: "Add to Watch Later"),
            icon: {
                Image(systemName: self.youtubePlayer.options.isInWatchLater ? "clock.fill" : "clock")
                    .windowFont(size: 15, weight: .regular)
                    .frame(width: self.scale.scaled(16), height: self.scale.scaled(16))
                    .foregroundStyle(self.youtubePlayer.options.isInWatchLater ? .artworkAccent : .artwork(.primary, else: .primary))
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .symbolEffect(.bounce, value: self.youtubePlayer.options.isInWatchLater)
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var airPlayButton: some View {
        PlayerBarIconButton(
            action: {
                HapticService.toggle()
                self.youtubePlayer.showAirPlayPicker(at: self.airPlayAnchor.screenPoint)
            },
            accessibilityLabel: String(localized: "AirPlay"),
            icon: {
                Image(systemName: "airplayvideo")
                    .windowFont(size: 16, weight: .regular)
                    .frame(width: self.scale.scaled(10), height: self.scale.scaled(16))
                    .foregroundStyle(.artworkPrimary)
            }
        )
        .background {
            AirPlayPickerAnchorView(anchor: self.airPlayAnchor)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var pictureInPictureButton: some View {
        let isFloating = self.youtubePlayer.surfaceLocation == .floating
        return PlayerBarIconButton(
            action: self.togglePictureInPicture,
            isSelected: isFloating,
            accessibilityID: AccessibilityID.YouTubeContent.watchPictureInPicture,
            accessibilityLabel: isFloating
                ? String(localized: "Pop video back into Kaset")
                : String(localized: "Picture in Picture")
        ) {
            Image(systemName: isFloating ? "pip.exit" : "pip.enter")
                .windowFont(size: 15, weight: .regular)
                .frame(width: self.scale.scaled(13), height: self.scale.scaled(14))
                .foregroundStyle(isFloating ? .artworkAccent : .artwork(.primary, else: .primary))
                .contentTransition(.symbolEffect(.replace))
        }
        .disabled(self.youtubePlayer.currentVideo == nil || self.youtubePlayer.isWindowFullscreen)
    }

    private func togglePictureInPicture() {
        guard !self.youtubePlayer.isWindowFullscreen else { return }
        HapticService.toggle()
        if self.youtubePlayer.surfaceLocation == .floating {
            self.youtubePlayer.requestPopIn()
        } else {
            self.youtubePlayer.popOutToWindow()
        }
    }
}
