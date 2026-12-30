import SwiftUI

struct SongListRow: View {
    enum Density {
        case compact
        case regular

        var thumbnailSize: CGFloat {
            self == .compact ? 40 : 44
        }

        var albumWidth: CGFloat {
            self == .compact ? 150 : 180
        }

        var verticalPadding: CGFloat {
            self == .compact ? 8 : 10
        }
    }

    let song: Song
    let density: Density
    let client: any YTMusicClientProtocol
    let play: () -> Void
    @Environment(\.mainWindowScale) private var scale
    @Environment(AuthService.self) private var authService

    var body: some View {
        HoverObservingRow { isHovered in
            Button(action: self.play) {
                HStack(spacing: 12) {
                    SongThumbnailView(song: self.song, size: self.scale.scaled(self.density.thumbnailSize).rounded(), cornerRadius: 4)
                    HStack(spacing: 6) {
                        Text(self.song.title)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if self.song.isExplicit {
                            ExplicitBadge()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Self.column(self.song.artistsDisplay, width: 150)
                    Self.column(self.song.album?.title ?? "", width: self.density.albumWidth)
                    LikeButton(song: self.song, isRowHovered: isHovered, allowsActions: self.authService.hasPersonalAccount)
                    Text(self.song.durationDisplay)
                        .windowFont(size: 12)
                        .foregroundStyle(.artworkSecondary)
                        .frame(width: self.scale.scaled(50), alignment: .trailing)
                }
                .windowFont(size: 14)
                .padding(.vertical, self.scale.scaled(self.density.verticalPadding))
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .contextMenu {
            SongContextMenu(song: self.song, client: self.client, play: self.play, showsGoToArtist: false)
        }
    }

    private static func column(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .foregroundStyle(.artworkSecondary)
            .lineLimit(1)
            .frame(width: width, alignment: .leading)
    }
}
