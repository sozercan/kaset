import SwiftUI

struct YouTubeWatchView: View {
    @Environment(\.mainWindowScale) private var scale
    let video: YouTubeVideo

    @Environment(AuthService.self) private var authService
    @Environment(AccountService.self) private var accountService
    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: YouTubeWatchViewModel

    init(video: YouTubeVideo, client: any YouTubeClientProtocol) {
        self.video = video
        self._viewModel = State(
            initialValue: YouTubeWatchViewModel(video: video, client: client)
        )
    }

    @State private var settings = SettingsManager.shared
    @State private var isVideoControlsRegionOnScreen = true
    @State private var stacksRelatedVideos = false
    @State private var scrollPosition = ScrollPosition(edge: .top)

    private var isCurrentVideo: Bool {
        self.youtubePlayer.currentVideo?.videoId == self.video.videoId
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
                    .onGeometryChange(for: Bool.self) { [bottomInset = self.bottomPlayerBarHeight, scale = self.scale] proxy in
                        YouTubeInlineControlsVisibility.isControlsRegionVisible(
                            videoSize: proxy.size,
                            visibleBounds: proxy.bounds(of: .scrollView),
                            bottomInset: bottomInset,
                            scale: scale
                        )
                    } action: { isVisible in
                        self.isVideoControlsRegionOnScreen = isVisible
                    }

                self.columnLayout {
                    self.mainColumn
                        .frame(maxWidth: .infinity, alignment: .leading)

                    YouTubeWatchRelatedColumn(
                        loadingState: self.viewModel.loadingState,
                        related: self.viewModel.data.related
                    )
                    .frame(width: self.stacksRelatedVideos ? nil : self.scale.scaled(360))
                }
                .foregroundStyle(.artworkPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .onGeometryChange(for: Bool.self) { [breakpoint = self.scale.scaled(680)] proxy in
            proxy.size.width < breakpoint
        } action: { narrow in
            self.stacksRelatedVideos = narrow
        }
        .scrollPosition(self.$scrollPosition)
        .modifier(ScrollTopBlur(showsGradient: true))
        .disabled(self.viewModel.ask.isExpanded)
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

    private var columnLayout: AnyLayout {
        self.stacksRelatedVideos
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 24))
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
                videoDuration: self.videoDuration,
                hasPersonalAccount: self.authService.hasPersonalAccount,
                replyAuthor: self.accountService.currentAccount.map { account in
                    (name: account.handle ?? account.name, avatarURL: account.thumbnailURL)
                }
            )
            .environment(\.openURL, OpenURLAction { self.openCommentLink($0) })
        }
    }

    private var videoDuration: TimeInterval? {
        if let duration = self.video.lengthText.flatMap(ParsingHelpers.parseDuration) {
            return duration
        }
        guard self.isCurrentVideo,
              self.youtubePlayer.duration > 0,
              !self.youtubePlayer.isShowingAd,
              self.youtubePlayer.currentVideo?.isLive != true
        else { return nil }
        return self.youtubePlayer.duration
    }

    private var askPlayerOffsetMilliseconds: Int64 {
        guard self.viewModel.ask.isExpanded, self.isCurrentVideo else { return 0 }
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
        self.showsControlsOnVideo ? 0 : self.scale.scaled(YouTubeInlineControlsVisibility.controlsRegionHeight)
    }

    @ViewBuilder
    private var videoSurface: some View {
        if self.presentsLiveSurface {
            YouTubeWatchSurfaceView(attachment: .inline(videoId: self.video.videoId))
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
        self.playVideo(from: chapter.startTime)
    }

    private func openCommentLink(_ url: URL) -> OpenURLAction.Result {
        guard let time = YouTubeCommentTimestamps.time(from: url) else { return .systemAction }
        guard self.canSeek else { return .handled }
        self.playVideo(from: time)
        if self.youtubePlayer.surfaceLocation != .floating {
            withAnimation(self.reduceMotion ? nil : .default) {
                self.scrollPosition.scrollTo(edge: .top)
            }
        }
        return .handled
    }

    private func playVideo(from time: TimeInterval) {
        if self.isCurrentVideo {
            self.youtubePlayer.seek(to: time)
        } else {
            self.startOrAdoptPlayback(startAt: time)
        }
    }

    private var canSeek: Bool {
        guard self.isCurrentVideo else { return true }
        return self.youtubePlayer.duration > 0
            && !self.youtubePlayer.isPlaybackLoading
            && !self.youtubePlayer.isShowingAd
    }

    private func canSeekToChapter(_ chapter: YouTubeChapter) -> Bool {
        if let chapterVideoId = chapter.videoId, chapterVideoId != self.video.videoId {
            return false
        }
        return self.canSeek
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
