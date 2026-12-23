import AppKit
import SwiftUI

struct MenuBarPlayerView: View {
    let services: AppServices
    let onOpenKaset: () -> Void

    @State private var scrub = SeekScrub.idle
    @State private var volumeBeforeMute = 1.0

    private var routesToVideo: Bool {
        self.services.routesToVideo
    }

    private var playerService: PlayerService {
        self.services.player
    }

    private var youtubePlayer: YouTubePlayerService {
        self.services.youtubePlayer
    }

    private var hasCurrentItem: Bool {
        self.routesToVideo ? self.youtubePlayer.currentVideo != nil : self.playerService.currentTrack != nil
    }

    private var progress: TimeInterval {
        self.routesToVideo ? self.youtubePlayer.progress : self.playerService.progress
    }

    private var duration: TimeInterval {
        self.routesToVideo ? self.youtubePlayer.duration : self.playerService.duration
    }

    private var isLive: Bool {
        self.routesToVideo ? self.youtubePlayer.currentVideo?.isLive == true : self.playerService.isCurrentItemLive
    }

    private var canSeek: Bool {
        if self.routesToVideo {
            return self.youtubePlayer.currentVideo != nil && self.youtubePlayer.duration > 0
                && !self.isLive && !self.youtubePlayer.isShowingAd
        }
        return SeekScrub.canSeek(self.playerService)
    }

    private var volume: Double {
        self.routesToVideo ? self.youtubePlayer.volume : self.playerService.volume
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            self.header
            self.timeline
            self.transport
            self.volumeSlider
            Divider()
            self.footer
        }
        .padding(14)
        .frame(width: 300)
    }

    private var header: some View {
        HStack(spacing: 12) {
            self.artwork
            VStack(alignment: .leading, spacing: 2) {
                Text(self.title)
                    .font(.headline)
                    .lineLimit(2)
                if let subtitle = self.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let detail = self.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if self.routesToVideo {
            return self.youtubePlayer.currentVideo?.title ?? String(localized: "Not Playing")
        }
        return self.playerService.currentTrack?.title ?? String(localized: "Not Playing")
    }

    private var subtitle: String? {
        self.routesToVideo ? self.youtubePlayer.currentVideo?.channelName : self.playerService.currentTrack?.artistsDisplay
    }

    private var detail: String? {
        self.routesToVideo ? nil : self.playerService.currentTrack?.album?.title
    }

    @ViewBuilder
    private var artwork: some View {
        if self.routesToVideo, let video = self.youtubePlayer.currentVideo {
            CachedAsyncImage(url: video.thumbnailURL, targetSize: CGSize(width: 112, height: 112)) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                self.artworkPlaceholder
            }
            .frame(width: 56, height: 56)
            .clipShape(.rect(cornerRadius: 8))
        } else if let track = self.playerService.currentTrack {
            SongThumbnailView(song: track, size: 56, cornerRadius: 8)
        } else {
            self.artworkPlaceholder
                .frame(width: 56, height: 56)
        }
    }

    private var artworkPlaceholder: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(.quaternary)
            .overlay {
                Image(systemName: "music.note")
                    .foregroundStyle(.secondary)
            }
    }

    private var timeline: some View {
        let time = self.scrub.time(progress: self.progress, duration: self.duration)
        return VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { self.scrub.fraction(progress: self.progress, duration: self.duration) },
                    set: { self.scrub = .scrubbing(to: $0) }
                ),
                in: 0 ... 1,
                onEditingChanged: self.scrubEditingChanged
            )
            .controlSize(.small)
            .tint(PackageResourceLookup.brandAccent)
            .disabled(!self.canSeek)
            .accessibilityLabel(String(localized: "Playback position"))
            .accessibilityValue(time.playbackClock)
            .accessibilityIdentifier(AccessibilityID.MenuBar.seekSlider)
            HStack {
                Text(time.playbackClock)
                Spacer()
                Text(self.isLive ? String(localized: "LIVE") : "-\((self.duration - time).playbackClock)")
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .seekScrubbing(
            self.$scrub,
            progress: self.progress,
            identity: self.currentItemID,
            canSeek: self.canSeek
        )
    }

    private var currentItemID: String {
        if self.routesToVideo {
            return self.youtubePlayer.currentVideo?.videoId ?? ""
        }
        return self.playerService.currentTrack?.videoId ?? ""
    }

    @ViewBuilder
    private var transport: some View {
        if self.routesToVideo {
            HStack(spacing: 18) {
                PlayerControlButton(control: self.videoControl(symbol: "backward.fill", label: String(localized: "Previous video")) {
                    self.youtubePlayer.skipBackward()
                }, size: 15)
                    .accessibilityIdentifier(AccessibilityID.MenuBar.previousButton)
                PlayerControlButton(control: self.videoControl(
                    symbol: self.youtubePlayer.isPlaying ? "pause.fill" : "play.fill",
                    label: self.youtubePlayer.isPlaying ? String(localized: "Pause") : String(localized: "Play")
                ) {
                    self.youtubePlayer.playPause()
                }, size: 24)
                    .accessibilityIdentifier(AccessibilityID.MenuBar.playPauseButton)
                PlayerControlButton(control: self.videoControl(symbol: "forward.fill", label: String(localized: "Next video")) {
                    Task { await self.youtubePlayer.skipForward() }
                }, size: 15)
                    .accessibilityIdentifier(AccessibilityID.MenuBar.nextButton)
            }
            .frame(maxWidth: .infinity)
            .disabled(!self.hasCurrentItem)
        } else {
            let player = self.playerService
            HStack(spacing: 18) {
                PlayerControlButton(control: .shuffle(player), size: 13)
                PlayerControlButton(control: .previous(player), size: 15)
                    .accessibilityIdentifier(AccessibilityID.MenuBar.previousButton)
                PlayerControlButton(control: .playPause(player), size: 24)
                    .accessibilityIdentifier(AccessibilityID.MenuBar.playPauseButton)
                PlayerControlButton(control: .next(player), size: 15)
                    .accessibilityIdentifier(AccessibilityID.MenuBar.nextButton)
                PlayerControlButton(control: .repeatMode(player), size: 13)
            }
            .frame(maxWidth: .infinity)
            .disabled(!self.hasCurrentItem)
        }
    }

    private func videoControl(symbol: String, label: String, action: @escaping () -> Void) -> PlayerControl {
        PlayerControl(symbol: symbol, label: label) {
            HapticService.playback()
            action()
        }
    }

    private var volumeSlider: some View {
        HStack(spacing: 8) {
            if self.routesToVideo {
                PlayerControlButton(control: PlayerControl(
                    symbol: PlayerControl.volumeSymbol(self.volume),
                    label: self.volume == 0 ? String(localized: "Unmute") : String(localized: "Mute"),
                    isActive: self.volume == 0
                ) {
                    self.toggleVideoMute()
                }, size: 13)
            } else {
                PlayerControlButton(control: .mute(self.playerService), size: 13)
            }
            Slider(
                value: Binding(
                    get: { self.volume },
                    set: { self.setVolume($0) }
                ),
                in: 0 ... 1
            )
            .controlSize(.small)
            .accessibilityLabel(String(localized: "Volume"))
            .accessibilityValue("\(Int(self.volume * 100))%")
            .accessibilityIdentifier(AccessibilityID.MenuBar.volumeSlider)
        }
    }

    private var footer: some View {
        HStack {
            Button(String(localized: "Open Kaset")) {
                self.onOpenKaset()
            }
            .buttonStyle(.plain)
            Spacer()
            Button(String(localized: "Quit Kaset")) {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .font(.caption)
    }

    private func setVolume(_ value: Double) {
        if self.routesToVideo {
            self.youtubePlayer.volume = value
        } else {
            self.playerService.setVolumeImmediately(value)
        }
    }

    private func toggleVideoMute() {
        if self.youtubePlayer.volume == 0 {
            self.youtubePlayer.volume = self.volumeBeforeMute > 0 ? self.volumeBeforeMute : 1
        } else {
            self.volumeBeforeMute = self.youtubePlayer.volume
            self.youtubePlayer.volume = 0
        }
    }

    private func scrubEditingChanged(_ editing: Bool) {
        guard !editing, let target = self.scrub.commit(duration: self.duration) else { return }
        if self.routesToVideo {
            self.youtubePlayer.seek(to: target)
        } else {
            let player = self.playerService
            Task { await player.seek(to: target) }
        }
    }
}
