import SwiftUI

struct YouTubeWatchView: View {
    let video: YouTubeVideo

    @Environment(\.deepColorTheme) private var theme
    @Environment(AuthService.self) private var authService
    @Environment(AccountService.self) private var accountService
    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @State private var viewModel: YouTubeWatchViewModel

    init(video: YouTubeVideo, client: any YouTubeClientProtocol) {
        self.video = video
        self._viewModel = State(
            initialValue: YouTubeWatchViewModel(video: video, client: client)
        )
    }

    @State private var settings = SettingsManager.shared
    @State private var isVideoControlsRegionOnScreen = true

    private var isCurrentVideo: Bool {
        self.youtubePlayer.currentVideo?.videoId == self.video.videoId
    }

    private var ambientLiveFraction: Double? {
        guard self.isCurrentVideo, self.youtubePlayer.duration > 0 else { return nil }
        return min(max(self.youtubePlayer.progress / self.youtubePlayer.duration, 0), 1)
    }

    private var askAccountScope: [AnyHashable] {
        [
            self.authService.accountIdentityGeneration,
            self.authService.hasPersonalAccount,
            self.accountService.currentAccountScopeID,
            self.accountService.currentAccount.map(\.isPrimary),
            self.accountService.verifiedIdentitySequence,
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                self.videoSurface
                    .onGeometryChange(for: Bool.self) { [bottomInset = self.bottomPlayerBarHeight] proxy in
                        YouTubeInlineControlsVisibility.isControlsRegionVisible(
                            videoSize: proxy.size,
                            visibleBounds: proxy.bounds(of: .scrollView),
                            bottomInset: bottomInset
                        )
                    } action: { isVisible in
                        self.isVideoControlsRegionOnScreen = isVisible
                    }

                HStack(alignment: .top, spacing: 24) {
                    self.mainColumn
                        .frame(maxWidth: .infinity, alignment: .leading)

                    YouTubeWatchRelatedColumn(
                        loadingState: self.viewModel.loadingState,
                        related: self.viewModel.data.related
                    )
                    .frame(width: 360)
                }
                .foregroundStyle(.artworkPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .modifier(ScrollTopBlur(showsGradient: self.settings.resolvedAmbientStyle == .off))
        .environment(\.deepColorTheme, self.settings.resolvedAmbientStyle == .off ? self.theme : nil)
        .tint(self.settings.resolvedAmbientStyle == .off ? self.theme?.accent.color : nil)
        .disabled(self.viewModel.ask.isExpanded)
        .ambientVideoBackdrop(
            videoId: self.video.videoId,
            thumbnailURL: self.video.thumbnailURL,
            style: self.settings.resolvedAmbientStyle,
            liveFraction: self.ambientLiveFraction,
            storyboardSpec: self.isCurrentVideo ? self.youtubePlayer.options.storyboardSpec : nil
        )
        .navigationTitle(String(localized: ""))
        .toolbarBackgroundVisibility(.hidden, for: .automatic)
        .toolbar {
            if self.viewModel.ask.isAvailable {
                ToolbarItem(placement: .primaryAction) {
                    YouTubeAskToolbarButton(viewModel: self.viewModel.ask)
                }
            }
        }
        .overlay {
            YouTubeAskFloatingOverlay(
                viewModel: self.viewModel.ask,
                playerOffsetMilliseconds: self.askPlayerOffsetMilliseconds
            )
        }
        .youtubeAskAccessibilityAnnouncements(viewModel: self.viewModel.ask)
        .task {
            self.startOrAdoptPlayback()
        }
        .task(id: self.askAccountScope) {
            await self.viewModel.load(scope: self.askAccountScope)
            YouTubeWatchPlaybackLifecycle.synchronizeLoadedData(
                videoId: self.video.videoId,
                player: self.youtubePlayer,
                data: self.viewModel.data
            )
        }
        .onDisappear {
            self.viewModel.cancel()
            self.youtubePlayer.inlineSurfaceWillDisappear(videoId: self.video.videoId)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .youtubePlayerBarInset(isHidden: self.showsControlsOnVideo)
    }

    private var mainColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            YouTubeWatchMetadataSection(
                video: self.video,
                viewModel: self.viewModel,
                showsSubscribe: self.authService.hasPersonalAccount
            )

            if !self.viewModel.data.chapters.isEmpty {
                ArtworkDivider()

                YouTubeChaptersSection(
                    chapters: self.viewModel.data.chapters,
                    isActiveChapter: self.isActiveChapter,
                    canSeekToChapter: self.canSeekToChapter,
                    seekToChapter: self.seekToChapter
                )
            }

            ArtworkDivider()

            YouTubeWatchCommentsSection(
                comments: self.viewModel.comments,
                hasPersonalAccount: self.authService.hasPersonalAccount,
                replyAuthor: self.accountService.currentAccount.map { account in
                    (name: account.handle ?? account.name, avatarURL: account.thumbnailURL)
                }
            )
        }
    }

    private var askPlayerOffsetMilliseconds: Int64 {
        guard self.isCurrentVideo else { return 0 }
        return YouTubeAskPlayerOffset.milliseconds(for: self.youtubePlayer.progress)
    }

    private var presentsLiveSurface: Bool {
        self.isCurrentVideo && self.youtubePlayer.surfaceLocation == .inline
    }

    private var showsControlsOnVideo: Bool {
        self.settings.showYouTubeControlsOnVideo
            && self.presentsLiveSurface
            && self.isVideoControlsRegionOnScreen
            && !self.viewModel.ask.isExpanded
    }

    private var bottomPlayerBarHeight: CGFloat {
        self.showsControlsOnVideo ? 0 : YouTubeInlineControlsVisibility.controlsRegionHeight
    }

    @ViewBuilder
    private var videoSurface: some View {
        if self.presentsLiveSurface {
            YouTubeWatchSurfaceView()
                .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchSurface)
                .aspectRatio(16 / 9, contentMode: .fit)
                .youtubeInlineVideoControls(isEnabled: self.showsControlsOnVideo)
                .clipShape(.rect(cornerRadius: 12))
        } else if self.isCurrentVideo, self.youtubePlayer.surfaceLocation == .floating {
            YouTubeWatchPoppedOutPlaceholder {
                self.youtubePlayer.dockInline()
                HapticService.toggle()
            }
        } else {
            YouTubeWatchThumbnailButton(thumbnailURL: self.video.thumbnailURL) {
                self.startOrAdoptPlayback()
            }
        }
    }

    private func startOrAdoptPlayback(startAt: Double? = nil) {
        YouTubeWatchPlaybackLifecycle.presentSurface(
            video: self.video,
            player: self.youtubePlayer,
            usesCookieFreeDataStore: self.authService.shouldUseCookieFreePlaybackDataStore,
            startAt: startAt,
            data: self.viewModel.data
        )
    }

    private func seekToChapter(_ chapter: YouTubeChapter) {
        guard self.canSeekToChapter(chapter) else { return }
        guard self.isCurrentVideo else {
            self.startOrAdoptPlayback(startAt: chapter.startTime)
            return
        }
        self.youtubePlayer.seek(to: chapter.startTime)
    }

    private func canSeekToChapter(_ chapter: YouTubeChapter) -> Bool {
        if let chapterVideoId = chapter.videoId, chapterVideoId != self.video.videoId {
            return false
        }
        guard self.isCurrentVideo else { return true }
        return self.youtubePlayer.duration > 0
            && !self.youtubePlayer.isPlaybackLoading
            && !self.youtubePlayer.isShowingAd
    }

    private func isActiveChapter(_ chapter: YouTubeChapter) -> Bool {
        guard self.isCurrentVideo else { return false }
        let currentTime = self.youtubePlayer.progress
        guard currentTime >= chapter.startTime else { return false }
        if let endTime = chapter.endTime {
            return currentTime < endTime
        }
        let chapters = self.viewModel.data.chapters
        guard let index = chapters.firstIndex(where: { $0.id == chapter.id }) else { return false }
        let nextIndex = chapters.index(after: index)
        guard nextIndex < chapters.endIndex else { return true }
        return currentTime < chapters[nextIndex].startTime
    }
}
