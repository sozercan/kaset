import SwiftUI

struct QueueRow: View {
    @Environment(\.mainWindowScale) private var scale
    let entry: QueueEntry
    let index: Int
    let isCurrent: Bool

    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService
    @State private var isHovering = false

    var body: some View {
        let song = self.entry.song
        HStack(spacing: 12) {
            self.indicator.frame(width: self.scale.scaled(24))
            SongThumbnailView(song: song, size: self.scale.scaled(40), cornerRadius: 4)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(song.title)
                        .windowFont(size: 13, weight: self.isCurrent ? .semibold : .regular)
                    if song.isExplicit {
                        ExplicitBadge()
                    }
                }
                Text(song.artistsDisplay.isEmpty ? String(localized: "Unknown Artist") : song.artistsDisplay)
                    .windowFont(size: 11)
                    .foregroundStyle(.artworkSecondary)
            }
            .lineLimit(1)
            Spacer()
            LikeButton(song: song, isRowHovered: self.isHovering, allowsActions: self.authService.hasPersonalAccount, isNestedInButton: false)
            if let duration = song.duration {
                Text(duration.playbackClock)
                    .windowFont(size: 11)
                    .foregroundStyle(.artworkTertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(self.rowBackground)
        .contentShape(.rect)
        .onTapGesture(perform: self.play)
        .onHover { self.isHovering = $0 }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, self.play)
        .contextMenu { self.menu }
    }

    private var rowBackground: AnyShapeStyle {
        if self.isCurrent {
            return AnyShapeStyle(.artwork(.surface, else: PackageResourceLookup.brandAccent.opacity(0.1)))
        }
        return self.isHovering ? AnyShapeStyle(.artwork(.surface, else: .primary.opacity(0.05))) : AnyShapeStyle(.clear)
    }

    @ViewBuilder
    private var indicator: some View {
        if self.isCurrent {
            if self.playerService.isPlaying {
                EqualizerView()
                    .frame(height: 12)
            } else {
                Image(systemName: "waveform")
                    .windowFont(size: 12, weight: .medium)
                    .foregroundStyle(.tertiary)
            }
        } else if self.entry.source == .suggested {
            Image(systemName: "sparkles")
                .windowFont(size: 12, weight: .semibold)
                .foregroundStyle(.artworkAccent)
                .accessibilityLabel(Text(String(localized: "Suggested")))
        } else {
            Text("\(self.index + 1)")
                .windowFont(size: 12)
                .foregroundStyle(.artworkTertiary)
        }
    }

    @ViewBuilder
    private var menu: some View {
        SongContextMenu(
            song: self.entry.song,
            queueEntryID: self.entry.id,
            client: self.playerService.ytMusicClient,
            play: self.playAction,
            showsGoToArtist: false,
            showsGoToAlbum: false
        )
        if !self.isCurrent {
            Divider()
            Button(role: .destructive) {
                self.playerService.queueEditor.removeFromQueue(entryIDs: [self.entry.id])
            } label: {
                Label(String(localized: "Remove from Queue"), systemImage: "minus.circle")
            }
        }
    }

    private var playAction: (() -> Void)? {
        self.isCurrent ? nil : { self.play() }
    }

    private func play() {
        QueueList.play(self.entry.id, on: self.playerService)
    }
}
