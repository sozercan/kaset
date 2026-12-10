import SwiftUI

struct QueueRow: View {
    let entry: QueueEntry
    let index: Int
    let isCurrent: Bool

    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService
    @State private var isHovering = false

    var body: some View {
        let song = self.entry.song
        HStack(spacing: 12) {
            self.indicator.frame(width: 24)
            SongThumbnailView(song: song, size: 40, cornerRadius: 4)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(song.title)
                        .font(.system(size: 13, weight: self.isCurrent ? .semibold : .regular))
                    if song.isExplicit == true {
                        ExplicitBadge()
                    }
                }
                Text(song.artistsDisplay.isEmpty ? String(localized: "Unknown Artist") : song.artistsDisplay)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer()
            LikeButton(song: song, isRowHovered: self.isHovering, allowsActions: self.authService.hasPersonalAccount, isNestedInButton: false)
            if let duration = song.duration {
                Text(duration.playbackClock)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(self.isCurrent ? PackageResourceLookup.brandAccent.opacity(0.1) : .primary.opacity(self.isHovering ? 0.05 : 0))
        .contentShape(.rect)
        .onTapGesture(perform: self.play)
        .onHover { self.isHovering = $0 }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, self.play)
        .contextMenu { self.menu }
    }

    @ViewBuilder
    private var indicator: some View {
        if self.isCurrent {
            Image(systemName: "waveform")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(self.playerService.isPlaying ? AnyShapeStyle(PackageResourceLookup.brandAccent) : AnyShapeStyle(.tertiary))
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: self.playerService.isPlaying)
        } else if self.entry.source == .suggested {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PackageResourceLookup.brandAccent)
                .accessibilityLabel(Text(String(localized: "Suggested")))
        } else {
            Text("\(self.index + 1)")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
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
