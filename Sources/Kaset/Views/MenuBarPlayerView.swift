import AppKit
import SwiftUI

struct MenuBarPlayerView: View {
    let onOpenKaset: () -> Void

    @Environment(PlayerService.self) private var playerService
    @State private var scrub = SeekScrub.idle

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            self.header
            self.timeline
            self.transport
            self.volume
            Divider()
            self.footer
        }
        .padding(14)
        .frame(width: 300)
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let track = self.playerService.currentTrack {
                SongThumbnailView(song: track, size: 56, cornerRadius: 8)
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.quaternary)
                    .frame(width: 56, height: 56)
                    .overlay {
                        Image(systemName: "music.note")
                            .foregroundStyle(.secondary)
                    }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(self.playerService.currentTrack?.title ?? String(localized: "Not Playing"))
                    .font(.headline)
                    .lineLimit(2)
                if let track = self.playerService.currentTrack {
                    if !track.artistsDisplay.isEmpty {
                        Text(track.artistsDisplay)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let album = track.album?.title, !album.isEmpty {
                        Text(album)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var timeline: some View {
        let player = self.playerService
        let canSeek = SeekScrub.canSeek(player)
        let time = self.scrub.time(progress: player.progress, duration: player.duration)
        return VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { self.scrub.fraction(progress: player.progress, duration: player.duration) },
                    set: { self.scrub = .scrubbing(to: $0) }
                ),
                in: 0 ... 1,
                onEditingChanged: self.scrubEditingChanged
            )
            .controlSize(.small)
            .tint(PackageResourceLookup.brandAccent)
            .disabled(!canSeek)
            .accessibilityLabel(String(localized: "Playback position"))
            .accessibilityValue(time.playbackClock)
            .accessibilityIdentifier(AccessibilityID.MenuBar.seekSlider)
            HStack {
                Text(time.playbackClock)
                Spacer()
                Text(player.isCurrentItemLive ? String(localized: "LIVE") : "-\((player.duration - time).playbackClock)")
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .seekScrubbing(
            self.$scrub,
            progress: player.progress,
            identity: player.currentTrack?.videoId ?? "",
            canSeek: canSeek
        )
    }

    private var transport: some View {
        let player = self.playerService
        return HStack(spacing: 18) {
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
        .disabled(player.currentTrack == nil)
    }

    private var volume: some View {
        HStack(spacing: 8) {
            PlayerControlButton(control: .mute(self.playerService), size: 13)
            Slider(
                value: Binding(
                    get: { self.playerService.volume },
                    set: { self.playerService.setVolumeImmediately($0) }
                ),
                in: 0 ... 1
            )
            .controlSize(.small)
            .accessibilityLabel(String(localized: "Volume"))
            .accessibilityValue("\(Int(self.playerService.volume * 100))%")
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

    private func scrubEditingChanged(_ editing: Bool) {
        guard !editing, let target = self.scrub.commit(duration: self.playerService.duration) else { return }
        let player = self.playerService
        Task { await player.seek(to: target) }
    }
}
