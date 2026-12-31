import SwiftUI

struct PlayerBarTransport: View {
    @Environment(PlayerService.self) private var playerService
    @Environment(NowPlayingTracklistProvider.self) private var tracklistProvider: NowPlayingTracklistProvider?

    @State private var settings = SettingsManager.shared
    @State private var scrub = SeekScrub.idle

    var body: some View {
        ZStack(alignment: .top) {
            if case let .error(message) = self.playerService.state {
                self.errorView(message: message)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if self.playerService.isShowingAd {
                PlayerBarAdIndicator()
                    .padding(.top, 18)
            } else {
                PlayerBarMusicTimeline(scrub: self.$scrub, segments: self.segments)
                    .padding(.top, 18)
                    .zIndex(1)
            }

            self.buttons
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var segments: [PlayerBarProgressSegment] {
        guard !self.playerService.isCurrentItemLive else { return [] }
        return PlayerBarProgressSegment.mixTracks(self.tracklistProvider?.tracklist, duration: self.playerService.duration)
    }

    private var buttons: some View {
        let player = self.playerService
        return HStack(spacing: 6) {
            if !self.segments.isEmpty, self.isVisible(.mixTracks) {
                PlayerBarMixTracksMenu(scrub: self.$scrub, segments: self.segments)
            }
            if self.isVisible(.airPlay) {
                AirPlayButton().accessibilityIdentifier(AccessibilityID.PlayerBar.airplayButton)
            }
            if self.isVisible(.shuffle) {
                PlayerControlButton(control: .shuffle(player)).accessibilityIdentifier(AccessibilityID.PlayerBar.shuffleButton)
            }
            PlayerControlButton(control: .previous(player), size: 13).accessibilityIdentifier(AccessibilityID.PlayerBar.previousButton)
            PlayerControlButton(control: .playPause(player), size: 20).accessibilityIdentifier(AccessibilityID.PlayerBar.playPauseButton)
            PlayerControlButton(control: .next(player), size: 13).accessibilityIdentifier(AccessibilityID.PlayerBar.nextButton)
            if self.isVisible(.repeat) {
                PlayerControlButton(control: .repeatMode(player)).accessibilityIdentifier(AccessibilityID.PlayerBar.repeatButton)
            }
            if self.isVisible(.volume) {
                PlayerBarVolumeButton()
            }
            if self.isVisible(.playbackDetails) {
                PlaybackStatisticsButton(compact: true)
            }
        }
        .contextMenu {
            PlayerBarCustomizationMenu(hiddenControls: self.$settings.hiddenPlayerBarControls)
        }
    }

    private func isVisible(_ control: PlayerBarControl) -> Bool {
        !self.settings.hiddenPlayerBarControls.contains(control)
    }

    private func errorView(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.system(size: 14))
            Text(message)
                .font(.system(size: 12))
                .lineLimit(1)
                .foregroundStyle(.artworkSecondary)
            Button {
                guard let track = self.playerService.currentTrack else { return }
                Task { await self.playerService.play(song: track) }
            } label: {
                Text("Retry", comment: "Button to retry failed playback")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.quaternary, in: .capsule)
        }
    }
}

private struct PlayerBarMusicTimeline: View {
    @Binding var scrub: SeekScrub
    let segments: [PlayerBarProgressSegment]

    @Environment(PlayerService.self) private var playerService

    var body: some View {
        let player = self.playerService
        PlayerBarProgressLane(
            scrub: self.$scrub,
            progress: player.progress,
            duration: player.duration,
            identity: player.currentTrack?.videoId ?? "",
            segments: self.segments,
            isLive: player.isCurrentItemLive,
            canSeek: SeekScrub.canSeek(player),
            isLoading: player.currentTrack != nil && (player.state == .loading || player.state == .buffering)
        ) { target in
            Task { await player.seek(to: target) }
        }
    }
}

private struct PlayerBarMixTracksMenu: View {
    @Binding var scrub: SeekScrub
    let segments: [PlayerBarProgressSegment]

    @Environment(PlayerService.self) private var playerService

    var body: some View {
        let player = self.playerService
        let current = self.segments.segment(at: self.scrub.fraction(progress: player.progress, duration: player.duration))
        PlayerBarIconMenu(
            accessibilityID: AccessibilityID.PlayerBar.mixTracksButton,
            accessibilityLabel: String(localized: "Mix tracks")
        ) {
            ForEach(self.segments) { segment in
                Toggle(segment.accessibilityDescription, isOn: Binding(
                    get: { segment.id == current?.id },
                    set: { _ in self.seek(to: segment) }
                ))
                .disabled(!SeekScrub.canSeek(player))
            }
        } icon: {
            Image(systemName: "list.number")
                .font(.system(size: 16))
        }
    }

    private func seek(to segment: PlayerBarProgressSegment) {
        let player = self.playerService
        guard SeekScrub.canSeek(player) else { return }
        let target = segment.start * player.duration
        self.scrub = .settling(target, since: .now)
        Task { await player.seek(to: target) }
    }
}
