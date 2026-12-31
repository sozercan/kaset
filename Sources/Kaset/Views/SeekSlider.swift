import SwiftUI

struct SeekSlider: View {
    enum Style {
        case mini
        case nowPlaying
    }

    var style = Style.mini

    @Environment(PlayerService.self) private var playerService
    @Environment(\.deepColorTheme) private var theme
    @State private var scrub = SeekScrub.idle

    var body: some View {
        let player = self.playerService
        let canSeek = player.duration > 0 && !player.isCurrentItemLive && !player.isShowingAd
        let time = self.scrub.time(progress: player.progress, duration: player.duration)
        let isMini = self.style == .mini
        VStack(spacing: isMini ? 8 : 4) {
            self.slider
                .disabled(!canSeek)
            HStack {
                Text(time.playbackClock)
                Spacer()
                Text(player.isCurrentItemLive ? String(localized: "LIVE") : "-\((player.duration - time).playbackClock)")
            }
            .font(.system(size: isMini ? 9 : 11, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.artwork(.secondary, else: .white.opacity(isMini ? 0.76 : 0.55)))
            .shadow(color: .black.opacity(isMini ? 0.56 : 0), radius: 2, y: 1)
            .overlay { WindowDragHandle() }
        }
        .seekScrubbing(self.$scrub, progress: player.progress, identity: player.currentTrack?.videoId ?? "", canSeek: canSeek)
    }

    @ViewBuilder
    private var slider: some View {
        let fraction = Binding(
            get: { self.scrub.fraction(progress: self.playerService.progress, duration: self.playerService.duration) },
            set: { self.scrub = .scrubbing(to: $0) }
        )
        switch self.style {
        case .mini:
            Slider(value: fraction, in: 0 ... 1, onEditingChanged: self.editingChanged)
                .controlSize(.small)
                .tint(self.theme?.accent.color ?? PackageResourceLookup.brandAccent)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.seekSlider)
                .accessibilityLabel(String(localized: "Playback position"))
                .accessibilityValue(self.scrub.time(progress: self.playerService.progress, duration: self.playerService.duration).playbackClock)
        case .nowPlaying:
            NowPlayingCapsuleSlider(
                value: fraction,
                accessibilityLabel: String(localized: "Playback position"),
                accessibilityValue: self.scrub.time(progress: self.playerService.progress, duration: self.playerService.duration).playbackClock,
                onEditingChanged: self.editingChanged
            )
        }
    }

    private func editingChanged(_ editing: Bool) {
        guard !editing, let target = self.scrub.commit(duration: self.playerService.duration) else { return }
        Task { await self.playerService.seek(to: target) }
    }
}
