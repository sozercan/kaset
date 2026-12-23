import SwiftUI

struct VideoRowView: View {
    let video: YouTubeVideo

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VideoThumbnailView(video: self.video, targetSize: CGSize(width: 160, height: 90))
                .frame(width: 160)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.video.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.video.channelName {
                    Text(channelName)
                        .font(.system(size: 11))
                        .foregroundStyle(.artworkSecondary)
                        .lineLimit(1)
                }

                let meta = [self.video.viewCountText, self.video.publishedText].compactMap(\.self)
                if !meta.isEmpty {
                    Text(meta.joined(separator: " · "))
                        .font(.system(size: 11))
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

struct ShortRowView: View {
    let short: YouTubeShort

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CachedAsyncImage(url: self.short.thumbnailURL, targetSize: CGSize(width: 90, height: 160)) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                Rectangle()
                    .fill(.quaternary)
            }
            .frame(width: 90, height: 160)
            .clipShape(.rect(cornerRadius: 8))
            .frame(width: 160)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.short.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                let meta = [self.short.channelName, self.short.viewCountText].compactMap(\.self)
                if !meta.isEmpty {
                    Text(meta.joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(.artworkSecondary)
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
            targetSize: CGSize(width: 48, height: 48)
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
        .frame(width: 48, height: 48)
        .clipShape(.circle)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(self.channel.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.artworkPrimary)
                .lineLimit(1)

            let meta = [self.channel.handle, self.channel.subscriberCountText]
                .compactMap(\.self)
            if !meta.isEmpty {
                Text(meta.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(.artworkSecondary)
                    .lineLimit(1)
            }

            if let snippet = self.channel.descriptionSnippet {
                Text(snippet)
                    .font(.system(size: 11))
                    .foregroundStyle(.artworkTertiary)
                    .lineLimit(2)
            }
        }
    }
}

struct YouTubePlaylistRowView: View {
    let playlist: YouTubePlaylist

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            YouTubePlaylistThumbnail(playlist: self.playlist, targetSize: CGSize(width: 160, height: 90), iconSize: nil)
                .frame(width: 160)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.playlist.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.playlist.channelName {
                    Text(channelName)
                        .font(.system(size: 11))
                        .foregroundStyle(.artworkSecondary)
                        .lineLimit(1)
                }

                Text("Playlist", comment: "Kind label on playlist rows")
                    .font(.system(size: 11))
                    .foregroundStyle(.artworkTertiary)
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct YouTubePlaylistCard: View {
    let playlist: YouTubePlaylist

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            YouTubePlaylistThumbnail(playlist: self.playlist, targetSize: CGSize(width: 320, height: 180), iconSize: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.playlist.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.playlist.channelName {
                    Text(channelName)
                        .font(.system(size: 11))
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
                        .font(self.iconSize.map { .system(size: $0) })
                        .foregroundStyle(.artworkTertiary)
                }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 8))
        .overlay(alignment: .bottomTrailing) {
            if let videoCountText = self.playlist.videoCountText {
                Text(videoCountText)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.75), in: .rect(cornerRadius: 4))
                    .foregroundStyle(.white)
                    .padding(6)
            }
        }
    }
}
