import SwiftUI

struct SearchResultRow: View {
    @Environment(\.mainWindowScale) private var scale
    let item: SearchResultItem
    let index: Int
    let client: any YTMusicClientProtocol
    let navigate: ContextMenuNavigate
    let open: () -> Void
    @Environment(AuthService.self) private var authService

    private var song: Song? {
        switch self.item {
        case let .song(song), let .video(song): song
        default: nil
        }
    }

    var body: some View {
        HoverObservingRow { isHovered in
            Button(action: self.open) {
                HStack(spacing: 12) {
                    CachedAsyncImage(url: self.item.thumbnailURL?.highQualityThumbnailURL, targetSize: CGSize(width: self.scale.scaled(48), height: self.scale.scaled(48))) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Rectangle()
                            .fill(.quaternary)
                            .overlay { Image(systemName: self.placeholderSymbol).foregroundStyle(.artworkSecondary) }
                    }
                    .frame(width: self.scale.scaled(48), height: self.scale.scaled(48))
                    .clipShape(.rect(cornerRadius: self.item.usesCircularThumbnail ? self.scale.scaled(24) : 6))
                    self.labels
                    Spacer()
                    if let song {
                        LikeButton(song: song, isRowHovered: isHovered, allowsActions: self.authService.hasPersonalAccount)
                    }
                    if self.item.videoId != nil {
                        Image(systemName: "play.circle")
                            .windowFont(.title2)
                            .foregroundStyle(.artworkSecondary)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.interactiveRow(cornerRadius: 6))
            .accessibilityIdentifier(AccessibilityID.Search.resultRow(index: self.index))
        }
        .contextMenu {
            SearchResultItemContextMenu(item: self.item, client: self.client, play: self.open, navigate: self.navigate)
        }
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(self.item.title)
                    .windowFont(size: 14)
                    .lineLimit(1)
                if self.song?.isExplicit == true {
                    ExplicitBadge()
                }
            }
            HStack(spacing: 4) {
                Text(self.item.resultType)
                    .foregroundStyle(.artworkSecondary)
                if let subtitle = self.item.subtitle {
                    Text(String(localized: "•"))
                        .foregroundStyle(.artworkTertiary)
                    Text(subtitle)
                        .foregroundStyle(.artworkSecondary)
                        .lineLimit(1)
                }
            }
            .windowFont(size: 11)
        }
    }

    private var placeholderSymbol: String {
        switch self.item {
        case .song: "music.note"
        case .video: "play.rectangle"
        case .album: "square.stack"
        case .audiobook: "books.vertical"
        case .artist: "person"
        case .profile: "person.crop.circle"
        case .playlist: "music.note.list"
        case .podcastShow: "mic.fill"
        case .podcastEpisode: "mic.badge.plus"
        }
    }
}
