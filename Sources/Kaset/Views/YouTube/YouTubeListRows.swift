import SwiftUI

struct VideoRowView: View {
    @Environment(\.mainWindowScale) private var scale
    let video: YouTubeVideo

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VideoThumbnailView(video: self.video, targetSize: self.scale.rowThumbnailSize)
                .frame(width: self.scale.rowThumbnailSize.width)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.video.title)
                    .windowFont(size: 13, weight: .semibold)
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.video.channelName {
                    Text(channelName)
                        .windowFont(size: 11)
                        .foregroundStyle(.artworkSecondary)
                        .lineLimit(1)
                }

                let meta = [self.video.viewCountText, self.video.publishedText].compactMap(\.self)
                if !meta.isEmpty {
                    Text(meta.joined(separator: " · "))
                        .windowFont(size: 11)
                        .foregroundStyle(.artworkTertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ChannelRowView: View {
    @Environment(\.mainWindowScale) private var scale
    let channel: YouTubeChannel

    var body: some View {
        HStack(spacing: 12) {
            self.avatar
            self.details
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var avatar: some View {
        CachedAsyncImage(
            url: self.channel.thumbnailURL,
            targetSize: CGSize(width: self.scale.scaled(48), height: self.scale.scaled(48))
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Circle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "person.fill")
                        .foregroundStyle(.artworkTertiary)
                }
        }
        .frame(width: self.scale.scaled(48), height: self.scale.scaled(48))
        .clipShape(.circle)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(self.channel.name)
                .windowFont(size: 13, weight: .semibold)
                .foregroundStyle(.artworkPrimary)
                .lineLimit(1)

            let meta = [self.channel.handle, self.channel.subscriberCountText]
                .compactMap(\.self)
            if !meta.isEmpty {
                Text(meta.joined(separator: " · "))
                    .windowFont(size: 11)
                    .foregroundStyle(.artworkSecondary)
                    .lineLimit(1)
            }

            if let snippet = self.channel.descriptionSnippet {
                Text(snippet)
                    .windowFont(size: 11)
                    .foregroundStyle(.artworkTertiary)
                    .lineLimit(2)
            }
        }
    }
}

struct YouTubePlaylistRowView: View {
    @Environment(\.mainWindowScale) private var scale
    let playlist: YouTubePlaylist

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            YouTubePlaylistThumbnail(playlist: self.playlist, targetSize: self.scale.rowThumbnailSize, iconSize: nil)
                .frame(width: self.scale.rowThumbnailSize.width)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.playlist.title)
                    .windowFont(size: 13, weight: .semibold)
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.playlist.channelName {
                    Text(channelName)
                        .windowFont(size: 11)
                        .foregroundStyle(.artworkSecondary)
                        .lineLimit(1)
                }

                Text("Playlist", comment: "Kind label on playlist rows")
                    .windowFont(size: 11)
                    .foregroundStyle(.artworkTertiary)
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct YouTubePlaylistCard: View {
    @Environment(\.mainWindowScale) private var scale
    let playlist: YouTubePlaylist

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            YouTubePlaylistThumbnail(playlist: self.playlist, targetSize: self.scale.thumbnailSize, iconSize: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.playlist.title)
                    .windowFont(size: 13, weight: .semibold)
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.playlist.channelName {
                    Text(channelName)
                        .windowFont(size: 11)
                        .foregroundStyle(.artworkSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct YouTubePlaylistThumbnail: View {
    @Environment(\.mainWindowScale) private var scale
    let playlist: YouTubePlaylist
    let targetSize: CGSize
    let iconSize: CGFloat?

    var body: some View {
        CachedAsyncImage(url: self.playlist.thumbnailURL, targetSize: self.targetSize) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "list.and.film")
                        .font(self.iconSize.map { .system(size: self.scale.scaled($0)) })
                        .foregroundStyle(.artworkTertiary)
                }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 8))
        .overlay(alignment: .bottomTrailing) {
            if let videoCountText = self.playlist.videoCountText {
                Text(videoCountText)
                    .windowFont(size: 10, weight: .semibold)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.75), in: .rect(cornerRadius: 4))
                    .foregroundStyle(.white)
                    .padding(6)
            }
        }
    }
}
