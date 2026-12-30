import SwiftUI

struct VideoCard: View {
    let video: YouTubeVideo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VideoThumbnailView(video: self.video)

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

                if let metaText = self.metaText {
                    Text(metaText)
                        .windowFont(size: 11)
                        .foregroundStyle(.artworkTertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(self.accessibilityText)
    }

    private var metaText: String? {
        let parts = [self.video.viewCountText, self.video.publishedText].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        var parts = [self.video.title]
        if let channelName = self.video.channelName {
            parts.append(channelName)
        }
        if let metaText = self.metaText {
            parts.append(metaText)
        }
        if let percent = self.video.watchedPercent {
            parts.append(String(
                localized: "Watched \(percent)%",
                comment: "Accessibility label for a partially-watched video card"
            ))
        }
        return parts.joined(separator: ", ")
    }
}

struct VideoThumbnailView: View {
    @Environment(\.mainWindowScale) private var scale
    let video: YouTubeVideo
    var targetSize: CGSize?

    var body: some View {
        CachedAsyncImage(
            url: self.video.thumbnailURL,
            targetSize: self.targetSize ?? self.scale.thumbnailSize
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "play.rectangle")
                        .windowFont(size: 24)
                        .foregroundStyle(.artworkTertiary)
                }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .overlay(alignment: .bottom) {
            if let percent = self.video.watchedPercent {
                self.watchedProgressBar(percent: percent)
            }
        }
        .clipShape(.rect(cornerRadius: 8))
        .overlay(alignment: .bottomTrailing) {
            self.badge
        }
    }

    @ViewBuilder
    private func watchedProgressBar(percent: Int) -> some View {
        let fraction = CGFloat(min(max(percent, 0), 100)) / 100
        ZStack(alignment: .leading) {
            Rectangle()
                .fill(.white.opacity(0.3))
            Rectangle()
                .fill(.red)
                .scaleEffect(x: fraction, anchor: .leading)
        }
        .frame(height: 3)
        .accessibilityElement()
        .accessibilityLabel(Text(
            "Watched \(percent)%",
            comment: "Accessibility label describing how much of a video has been watched"
        ))
    }

    @ViewBuilder
    private var badge: some View {
        if self.video.isLive {
            Text("LIVE", comment: "Badge on live stream thumbnails")
                .windowFont(size: 10, weight: .bold)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.red.opacity(0.9), in: .rect(cornerRadius: 4))
                .foregroundStyle(.white)
                .padding(6)
        } else if let lengthText = self.video.lengthText {
            Text(lengthText)
                .windowFont(size: 10, weight: .semibold).monospacedDigit()
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.75), in: .rect(cornerRadius: 4))
                .foregroundStyle(.white)
                .padding(6)
        }
    }
}

#Preview {
    VideoCard(
        video: YouTubeVideo(
            videoId: "preview",
            title: "A Very Interesting Video About Swift Concurrency and Other Things",
            channelName: "Apple Developer",
            lengthText: "28:01",
            viewCountText: "29K views",
            publishedText: "1 year ago",
            watchedPercent: 65
        )
    )
    .frame(width: 320)
    .padding()
}

extension MainWindowScale {
    var thumbnailSize: CGSize {
        CGSize(width: self.scaled(320), height: self.scaled(180))
    }

    var rowThumbnailSize: CGSize {
        CGSize(width: self.scaled(160), height: self.scaled(90))
    }
}
