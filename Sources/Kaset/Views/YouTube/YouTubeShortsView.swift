import SwiftUI

struct YouTubeShortsView: View {
    let loader: YouTubeLoader<[YouTubeShort]>

    var body: some View {
        YouTubeLoaderView(
            loader: self.loader,
            empty: YouTubeEmptyState(
                title: String(localized: "No Shorts right now"),
                systemImage: "rectangle.portrait.on.rectangle.portrait.angled",
                description: Text("Shorts from your feed appear here.", comment: "Empty Shorts surface description")
            ),
            isEmpty: \.isEmpty
        ) { shorts in
            YouTubeShortsPager(shorts: shorts)
        }
        .navigationTitle(Text("Shorts", comment: "YouTube Shorts title"))
    }
}

struct YouTubeShortsPager: View {
    let shorts: [YouTubeShort]
    @Environment(AuthService.self) private var authService
    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentShortId: String?

    init(shorts: [YouTubeShort], startingAt videoId: String? = nil) {
        self.shorts = shorts
        self._currentShortId = State(initialValue: videoId)
    }

    private var page: YouTubeSurfacePage {
        .shorts(self.shorts.map(YouTubePlayingVideo.init))
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(self.shorts) { short in
                    ShortPage(
                        short: short,
                        isActive: self.isPresenting(short)
                    )
                    .containerRelativeFrame(.vertical)
                    .id(short.videoId)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        .scrollPosition(id: self.$currentShortId)
        .scrollIndicators(.hidden)
        .background(.black)
        .onChange(of: self.currentShortId) { _, shortId in
            guard let shortId else { return }
            self.play(shortId: shortId)
        }
        .onChange(of: self.shorts) {
            self.youtubePlayer.pageDidAppear(self.page)
        }
        .onChange(of: self.youtubePlayer.surface) {
            self.followSurface()
        }
        .onChange(of: self.youtubePlayer.lastVideoEnd) { _, end in
            guard let end else { return }
            self.advance(afterEnded: end.videoId)
        }
        .task { self.open() }
        .onDisappear {
            self.youtubePlayer.pageDidDisappear(self.page)
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.shortsPager)
    }

    private func open() {
        self.youtubePlayer.pageDidAppear(self.page)
        if self.currentShortId == nil {
            self.followSurface()
        }
        guard let shortId = self.currentShortId ?? self.shorts.first?.videoId else { return }
        self.currentShortId = shortId
        self.play(shortId: shortId)
    }

    private func isPresenting(_ short: YouTubeShort) -> Bool {
        self.youtubePlayer.surface.host == .shorts(videoId: short.videoId)
    }

    private func followSurface() {
        guard case let .docked(.shorts(videoId)) = self.youtubePlayer.surface, videoId != self.currentShortId else { return }
        withAnimation(self.reduceMotion ? nil : .default) {
            self.currentShortId = videoId
        }
    }

    private func play(shortId: String) {
        guard let short = self.shorts.first(where: { $0.videoId == shortId }), self.youtubePlayer.currentVideo?.videoId != short.videoId else { return }
        self.youtubePlayer.pageDidAppear(self.page)
        self.youtubePlayer.play(video: .init(short), usesCookieFreeDataStore: self.authService.shouldUseCookieFreePlaybackDataStore)
    }

    private func advance(afterEnded videoId: String) {
        guard SettingsManager.shared.autoAdvanceShorts,
              videoId == self.currentShortId,
              self.youtubePlayer.surface.host == .shorts(videoId: videoId),
              let index = self.shorts.firstIndex(where: { $0.videoId == videoId }),
              let next = self.shorts.dropFirst(index + 1).first
        else { return }
        withAnimation(self.reduceMotion ? nil : .default) {
            self.currentShortId = next.videoId
        }
    }
}

private struct ShortPage: View {
    let short: YouTubeShort
    let isActive: Bool

    var body: some View {
        Group {
            if self.isActive {
                YouTubeWatchSurfaceView(slot: .page(.shorts(videoId: self.short.videoId)))
            } else {
                CachedAsyncImage(
                    url: self.short.thumbnailURL,
                    targetSize: CGSize(width: 540, height: 960)
                ) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    Rectangle()
                        .fill(.black)
                        .overlay {
                            ProgressView()
                                .controlSize(.small)
                        }
                }
            }
        }
        .aspectRatio(9 / 16, contentMode: .fit)
        .overlay(alignment: .bottom) {
            self.infoOverlay
                .allowsHitTesting(false)
        }
        .clipShape(.rect(cornerRadius: 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(self.short.title)
    }

    private var infoOverlay: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(self.short.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)

            let detail = [self.short.channelName, self.short.viewCountText]
                .compactMap(\.self)
                .joined(separator: " · ")
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            LinearGradient(
                colors: [.clear, .black.opacity(0.6)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
    }
}

extension AccessibilityID.YouTubeContent {
    static let shortsPager = "youtubeContent.shortsPager"
}
