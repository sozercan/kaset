// swiftlint:disable file_length

import SwiftUI

// MARK: - YouTubeWatchView

/// Watch page for a YouTube video: the extracted video surface with native
/// controls, metadata, and the related list.
///
/// The surface is the singleton `YouTubeWatchWebView`, docked here while
/// this view owns it. Navigating away while playing hands the surface off
/// to the floating window (`YouTubeVideoWindowController`).
struct YouTubeWatchView: View {
    fileprivate static let brandAccent = PackageResourceLookup.brandAccent

    let video: YouTubeVideo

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

    @State private var commentDraft = ""
    @State private var settings = SettingsManager.shared
    @State private var isVideoControlsRegionOnScreen = true

    /// The ambient backdrop style to render: the user's chosen style, or `.off`
    /// when they've disabled the feature in Settings → YouTube.
    private var ambientStyle: AmbientBackdropStyle {
        self.settings.resolvedAmbientStyle
    }

    /// 0…1 playback position, only while THIS view's video is the one playing,
    /// for the `.live` storyboard crossfade. `nil` otherwise (guards NaN when
    /// duration is still 0 at cold load).
    private var ambientLiveFraction: Double? {
        guard self.youtubePlayer.currentVideo?.videoId == self.video.videoId,
              self.youtubePlayer.duration > 0
        else { return nil }
        return min(max(self.youtubePlayer.progress / self.youtubePlayer.duration, 0), 1)
    }

    /// Storyboard spec for the fine-grained `.live` color, but only while THIS
    /// view's video is the one playing — so a previous video's sheets never
    /// tint a newly-opened watch page.
    private var ambientStoryboardSpec: String? {
        guard self.youtubePlayer.currentVideo?.videoId == self.video.videoId else {
            return nil
        }
        return self.youtubePlayer.storyboardSpec
    }

    private var askAccountScope: YouTubeAskAccountScopeObservation {
        YouTubeAskAccountScopeObservation(
            authenticationGeneration: self.authService.accountIdentityGeneration,
            hasPersonalAccount: self.authService.hasPersonalAccount,
            accountScopeID: self.accountService.currentAccountScopeID,
            isPrimaryAccount: self.accountService.currentAccount?.isPrimary,
            verifiedIdentitySequence: self.accountService.verifiedIdentitySequence
        )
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

                // Below the video: title/metadata + chapters/comments down the
                // left, the related rail down the right.
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 16) {
                        self.metadataSection

                        if !self.viewModel.data.chapters.isEmpty {
                            Divider()

                            self.chaptersSection
                        }

                        Divider()

                        self.commentsSection
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    self.relatedColumn
                        .frame(width: 360)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .disabled(self.viewModel.ask.isExpanded)
        // PROTOTYPE: full-bleed ambient color behind the page. `.ignoresSafeArea`
        // (inside the modifier) lets it bleed under the bottom player-bar inset,
        // so the bar's Liquid Glass capsule refracts the live color.
        .ambientVideoBackdrop(
            videoId: self.video.videoId,
            thumbnailURL: self.video.thumbnailURL,
            style: self.ambientStyle,
            liveFraction: self.ambientLiveFraction,
            storyboardSpec: self.ambientStoryboardSpec
        )
        // The in-page metadata shows the title; keep the bar clean.
        .navigationTitle(String(localized: ""))
        // Let the ambient reach under the nav bar, like the other accent pages.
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
            let accountScope = self.askAccountScope
            await self.viewModel.load(accountScope: accountScope)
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

    private var askPlayerOffsetMilliseconds: Int64 {
        guard self.youtubePlayer.currentVideo?.videoId == self.video.videoId else {
            return 0
        }
        return YouTubeAskPlayerOffset.milliseconds(for: self.youtubePlayer.progress)
    }

    // MARK: - Video Surface

    /// Whether this view currently presents the live playback surface.
    private var presentsLiveSurface: Bool {
        self.youtubePlayer.currentVideo?.videoId == self.video.videoId
            && self.youtubePlayer.surfaceLocation == .inline
    }

    /// Whether the player controls sit on the docked video instead of the
    /// bottom bar (Settings → YouTube → Show Controls on Video). Only while the
    /// strip they occupy is on screen: scrolled down to the comments, or with a
    /// tall video's bottom edge below the fold, the bottom bar takes them back
    /// so exactly one bar is reachable at a time. Ask Gemini disables and
    /// covers the page, so the bottom bar (outside both) takes over while it's
    /// open.
    private var showsControlsOnVideo: Bool {
        self.settings.showYouTubeControlsOnVideo
            && self.presentsLiveSurface
            && self.isVideoControlsRegionOnScreen
            && !self.viewModel.ask.isExpanded
    }

    /// Height of the bottom bar inset while it is shown.
    private var bottomPlayerBarHeight: CGFloat {
        self.showsControlsOnVideo ? 0 : YouTubeInlineControlsVisibility.controlsRegionHeight
    }

    /// Whether this view's video is currently playing in the floating window.
    private var playsInFloatingWindow: Bool {
        self.youtubePlayer.currentVideo?.videoId == self.video.videoId
            && self.youtubePlayer.surfaceLocation == .floating
    }

    @ViewBuilder
    private var videoSurface: some View {
        if self.presentsLiveSurface {
            // Clean video surface — playback is controlled from the Liquid
            // Glass player bar, at the bottom of the window or on the video.
            YouTubeWatchSurfaceView()
                .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchSurface)
                .aspectRatio(16 / 9, contentMode: .fit)
                .youtubeInlineVideoControls(isEnabled: self.showsControlsOnVideo)
                .clipShape(.rect(cornerRadius: 12))
        } else if self.playsInFloatingWindow {
            // Native PiP-style placeholder while the video plays in the
            // pop-out window.
            Rectangle()
                .fill(.black)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    VStack(spacing: 12) {
                        Image(systemName: "pip.exit")
                            .font(.system(size: 40))
                            .foregroundStyle(.white.opacity(0.7))
                        Text("This video is playing in the pop-out player.", comment: "Watch view placeholder while popped out")
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.7))
                        Button {
                            self.youtubePlayer.dockInline()
                            HapticService.toggle()
                        } label: {
                            Text("Move Video Here", comment: "Button that docks the popped-out video back inline")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchMoveHere)
                    }
                }
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchSurface)
        } else {
            Button {
                self.startOrAdoptPlayback()
            } label: {
                CachedAsyncImage(
                    url: self.video.thumbnailURL,
                    targetSize: CGSize(width: 1280, height: 720)
                ) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    Rectangle().fill(.black)
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(radius: 8)
                }
                .clipShape(.rect(cornerRadius: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Play video"))
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchSurface)
        }
    }

    /// Starts playback of this view's video, or adopts the surface if this
    /// video is already playing (e.g. docking back from the floating window).
    private func startOrAdoptPlayback(startAt: Double? = nil) {
        YouTubeWatchPlaybackLifecycle.presentSurface(
            video: self.video,
            player: self.youtubePlayer,
            usesCookieFreeDataStore: self.authService.shouldUseCookieFreePlaybackDataStore,
            startAt: startAt,
            data: self.viewModel.data
        )
    }

    // MARK: - Metadata

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(self.viewModel.data.videoTitle ?? self.video.title)
                .font(.title2.bold())
                .lineLimit(3)

            let meta = [
                self.viewModel.data.viewCountText ?? self.video.viewCountText,
                self.viewModel.data.publishedText ?? self.video.publishedText,
            ].compactMap(\.self)
            if !meta.isEmpty {
                Text(meta.joined(separator: " · "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let channel = self.viewModel.data.channel {
                HStack(spacing: 12) {
                    NavigationLink(value: YouTubeRoute.channel(channelId: channel.channelId)) {
                        HStack(spacing: 10) {
                            CachedAsyncImage(
                                url: channel.thumbnailURL,
                                targetSize: CGSize(width: 36, height: 36)
                            ) { image in
                                image
                                    .resizable()
                                    .scaledToFill()
                            } placeholder: {
                                Circle().fill(.quaternary)
                            }
                            .frame(width: 36, height: 36)
                            .clipShape(.circle)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(channel.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)
                                if let subscriberCountText = channel.subscriberCountText {
                                    Text(subscriberCountText)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if self.hasPersonalAccount {
                        self.subscribeButton
                    }

                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var subscribeButton: some View {
        Button {
            Task {
                await self.viewModel.toggleSubscribed()
            }
        } label: {
            Text(
                self.viewModel.isSubscribed
                    ? String(localized: "Subscribed")
                    : String(localized: "Subscribe")
            )
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(self.viewModel.isSubscribed ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .padding(.horizontal, 16)
            // Same height as the avatar / name + subscriber-count block.
            .frame(height: 36)
            .compatGlass(
                interactive: true,
                tint: self.viewModel.isSubscribed ? nil : Self.brandAccent,
                in: Capsule()
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.subscribeButton)
    }

    // MARK: - Chapters

    private var chaptersSection: some View {
        YouTubeChaptersSection(
            chapters: self.viewModel.data.chapters,
            isActiveChapter: self.isActiveChapter,
            canSeekToChapter: self.canSeekToChapter,
            seekToChapter: self.seekToChapter
        )
    }

    private func seekToChapter(_ chapter: YouTubeChapter) {
        guard self.canSeekToChapter(chapter) else { return }
        if self.youtubePlayer.currentVideo?.videoId != self.video.videoId {
            self.startOrAdoptPlayback(startAt: chapter.startTime)
            return
        }
        self.youtubePlayer.seek(to: chapter.startTime)
    }

    private func canSeekToChapter(_ chapter: YouTubeChapter) -> Bool {
        if let chapterVideoId = chapter.videoId, chapterVideoId != self.video.videoId {
            return false
        }
        guard self.youtubePlayer.currentVideo?.videoId == self.video.videoId else {
            return true
        }
        return self.youtubePlayer.duration > 0
            && !self.youtubePlayer.isPlaybackLoading
            && !self.youtubePlayer.isShowingAd
    }

    private func isActiveChapter(_ chapter: YouTubeChapter) -> Bool {
        guard self.youtubePlayer.currentVideo?.videoId == self.video.videoId else { return false }
        let currentTime = self.youtubePlayer.progress
        guard currentTime >= chapter.startTime else { return false }
        if let endTime = chapter.endTime {
            return currentTime < endTime
        }
        guard let index = self.viewModel.data.chapters.firstIndex(where: { $0.id == chapter.id }) else {
            return false
        }
        let nextIndex = self.viewModel.data.chapters.index(after: index)
        guard nextIndex < self.viewModel.data.chapters.endIndex else { return true }
        return currentTime < self.viewModel.data.chapters[nextIndex].startTime
    }

    // MARK: - Related Column

    private var relatedColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Related", comment: "Related videos section header")
                .font(.title3.bold())

            switch self.viewModel.loadingState {
            case .idle, .loading:
                ForEach(0 ..< 5, id: \.self) { _ in
                    HStack(spacing: 12) {
                        SkeletonView.rectangle(cornerRadius: 8)
                            .frame(width: 140, height: 79)
                        VStack(alignment: .leading, spacing: 6) {
                            SkeletonView.rectangle(cornerRadius: 4)
                                .frame(width: 160, height: 12)
                            SkeletonView.rectangle(cornerRadius: 4)
                                .frame(width: 100, height: 10)
                        }
                        Spacer(minLength: 0)
                    }
                }
            case let .error(error):
                Text(error.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            case .loaded, .loadingMore:
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(self.viewModel.data.related) { related in
                        NavigationLink(value: YouTubeRoute.watch(related)) {
                            RelatedVideoRow(video: related)
                        }
                        .buttonStyle(.interactiveRow)
                    }
                }
            }
        }
    }

    // MARK: - Comments

    private var commentsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Comments", comment: "Comments section header")
                .font(.title3.bold())

            self.commentComposer

            if self.viewModel.comments.isEmpty, !self.viewModel.isLoadingComments {
                Text("No comments yet.", comment: "Empty comments section")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(self.viewModel.comments) { comment in
                        CommentThread(
                            comment: comment,
                            viewModel: self.viewModel,
                            allowsActions: self.hasPersonalAccount,
                            replyAuthor: self.replyAuthor
                        )
                    }
                }
            }

            if self.viewModel.isLoadingComments {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
            } else if self.viewModel.canLoadMoreComments {
                Button {
                    Task {
                        await self.viewModel.loadMoreComments()
                    }
                } label: {
                    Text("Show more comments", comment: "Load more comments button")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Self.brandAccent, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.commentsSection)
    }

    private var commentComposer: some View {
        HStack(spacing: 10) {
            TextField(
                self.hasPersonalAccount && self.viewModel.canComment
                    ? String(localized: "Add a comment…")
                    : String(localized: "Sign in to comment"),
                text: self.$commentDraft
            )
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(.quaternary.opacity(0.5), in: Capsule())
            .disabled(!self.hasPersonalAccount || !self.viewModel.canComment)
            .onSubmit {
                self.submitComment()
            }
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.commentField)

            Button {
                self.submitComment()
            } label: {
                Group {
                    if self.viewModel.isPostingComment {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .frame(width: 30, height: 30)
                .foregroundStyle(self.hasCommentDraft ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .compatGlass(
                    interactive: true,
                    tint: self.hasCommentDraft && self.viewModel.canComment ? Self.brandAccent : nil,
                    in: Circle()
                )
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(
                !self.hasPersonalAccount
                    || !self.viewModel.canComment
                    || self.viewModel.isPostingComment
                    || self.commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
            .accessibilityLabel(String(localized: "Post comment"))
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.commentPostButton)
        }
    }

    private var hasPersonalAccount: Bool {
        self.authService.hasPersonalAccount
    }

    /// The signed-in account as replies show it: by handle, like YouTube's
    /// own comments, and its avatar.
    private var replyAuthor: (name: String, avatarURL: URL?)? {
        self.accountService.currentAccount.map { account in
            (name: account.handle ?? account.name, avatarURL: account.thumbnailURL)
        }
    }

    /// Whether the composer holds postable text (drives the send accent).
    private var hasCommentDraft: Bool {
        !self.commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submitComment() {
        let draft = self.commentDraft
        Task {
            if await self.viewModel.postComment(text: draft) {
                self.commentDraft = ""
            }
        }
    }
}

// MARK: - CommentThread

/// A comment with its action row (like/dislike, reply, replies), the reply
/// field when the comment or one of its replies is being replied to, and,
/// when expanded, its indented reply thread.
private struct CommentThread: View {
    let comment: YouTubeComment
    let viewModel: YouTubeWatchViewModel
    let allowsActions: Bool
    /// The signed-in account's name and avatar, for the reply field and the
    /// replies posted from it.
    let replyAuthor: (name: String, avatarURL: URL?)?

    @State private var showsReplies = false
    /// The comment the reply field answers: this thread's or one of its replies.
    @State private var replyTarget: YouTubeComment?
    @State private var replyDraft = ""

    /// Indent of replies and the reply field under the parent comment's text.
    private static let replyIndent: CGFloat = 38

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            self.rowWithReplyField(for: self.comment)

            if self.comment.repliesContinuation != nil {
                Button {
                    self.showsReplies.toggle()
                    if self.showsReplies {
                        Task {
                            await self.viewModel.loadReplies(for: self.comment)
                        }
                    }
                } label: {
                    Label(
                        self.showsReplies
                            ? String(localized: "Hide replies")
                            : String(localized: "View replies"),
                        systemImage: self.showsReplies ? "chevron.up" : "chevron.down"
                    )
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .padding(.leading, Self.replyIndent)
            }

            if self.showsReplies {
                if self.viewModel.loadingReplies.contains(self.comment.id) {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.leading, Self.replyIndent)
                } else if let replies = self.viewModel.repliesByComment[self.comment.id] {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(replies) { reply in
                            self.rowWithReplyField(for: reply)
                        }
                    }
                    .padding(.leading, Self.replyIndent)
                }
            } else {
                let confirmed = self.viewModel.confirmedPostedReplies(inThread: self.comment.id)
                if !confirmed.isEmpty {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(confirmed) { reply in
                            self.rowWithReplyField(for: reply)
                        }
                    }
                    .padding(.leading, Self.replyIndent)
                }
            }

            // Replies posted from here stay at the end of the thread, shown
            // whether or not the loaded replies are expanded.
            if let posted = self.viewModel.postedReplies[self.comment.id], !posted.isEmpty {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(posted) { reply in
                        self.row(for: reply)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.leading, Self.replyIndent)
            }
        }
        .animation(.easeOut(duration: 0.2), value: self.replyTarget?.id)
        .animation(.easeOut(duration: 0.2), value: self.viewModel.postedReplies[self.comment.id]?.count)
    }

    /// A comment row followed by the reply field while it is the reply target.
    private func rowWithReplyField(for comment: YouTubeComment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            self.row(for: comment)

            if self.replyTarget?.id == comment.id {
                CommentReplyField(
                    draft: self.$replyDraft,
                    avatarURL: self.replyAuthor?.avatarURL,
                    isPosting: self.viewModel.postingReplyThreads.contains(self.comment.id),
                    canPost: self.canPostReply,
                    onCancel: self.cancelReply,
                    onPost: self.postReply
                )
                .padding(.leading, Self.replyIndent)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func row(for comment: YouTubeComment) -> some View {
        CommentRow(
            comment: comment,
            isLiked: self.viewModel.likedComments.contains(comment.id),
            isDisliked: self.viewModel.dislikedComments.contains(comment.id),
            isReplying: self.replyTarget?.id == comment.id,
            onLike: {
                Task {
                    await self.viewModel.likeComment(comment)
                }
            },
            onDislike: {
                Task {
                    await self.viewModel.dislikeComment(comment)
                }
            },
            onReply: comment.replyParams == nil ? nil : {
                self.startReply(to: comment)
            },
            allowsActions: self.allowsActions
        )
    }

    // MARK: Replying

    private var canPostReply: Bool {
        CommentReplyDraft.canPost(self.replyDraft, replyingTo: self.replyTarget)
    }

    /// Opens the reply field under `comment`. Pressing Reply on the open
    /// field's comment closes it unless something was typed. Moving the field
    /// to another comment keeps typed text and swaps the mention.
    private func startReply(to comment: YouTubeComment) {
        if self.replyTarget?.id == comment.id {
            if CommentReplyDraft.isUntouched(self.replyDraft, replyingTo: self.replyTarget) {
                self.cancelReply()
            }
            return
        }
        self.replyDraft = CommentReplyDraft.moving(self.replyDraft, from: self.replyTarget, to: comment)
        self.replyTarget = comment
    }

    private func cancelReply() {
        self.replyTarget = nil
        self.replyDraft = ""
    }

    private func postReply() {
        guard let target = self.replyTarget, self.canPostReply else { return }
        let draft = self.replyDraft
        Task {
            let posted = await self.viewModel.postReply(
                text: draft,
                to: target,
                inThread: self.comment,
                author: self.replyAuthor
            )
            // Leave the field alone if it moved or changed while posting.
            if posted, self.replyTarget?.id == target.id, self.replyDraft == draft {
                self.cancelReply()
            }
        }
    }
}

// MARK: - CommentReplyField

/// The inline field for replying to a comment: the account's avatar, a
/// growing text field, Cancel, and a send button like the comment composer's.
/// It takes focus when it appears, with the caret at the end. Return posts,
/// Escape cancels.
private struct CommentReplyField: View {
    @Binding var draft: String
    let avatarURL: URL?
    let isPosting: Bool
    let canPost: Bool
    let onCancel: () -> Void
    let onPost: () -> Void

    @FocusState private var isFocused: Bool
    @State private var selection: TextSelection?

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            CachedAsyncImage(
                url: self.avatarURL,
                targetSize: CGSize(width: 24, height: 24)
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                Circle()
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
            }
            .frame(width: 24, height: 24)
            .clipShape(.circle)
            .padding(.bottom, 3)

            TextField(String(localized: "Add a reply…"), text: self.$draft, selection: self.$selection, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .lineLimit(1 ... 6)
                .focused(self.$isFocused)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .onSubmit(self.onPost)
                .onExitCommand {
                    if !self.isPosting {
                        self.onCancel()
                    }
                }
                .disabled(self.isPosting)
                .accessibilityLabel(String(localized: "Add a reply…"))

            Button(action: self.onCancel) {
                Text("Cancel")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(self.isPosting)

            Button(action: self.onPost) {
                Group {
                    if self.isPosting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .frame(width: 30, height: 30)
                .foregroundStyle(self.canPost ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .compatGlass(
                    interactive: true,
                    tint: self.canPost ? YouTubeWatchView.brandAccent : nil,
                    in: Circle()
                )
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!self.canPost || self.isPosting)
            .accessibilityLabel(String(localized: "Post reply"))
        }
        .task {
            // Let the inserted field join the focus hierarchy before requesting focus.
            await Task.yield()
            guard !Task.isCancelled else { return }
            self.isFocused = true
            // Focusing selects the whole draft; put the caret after a prefilled
            // mention instead, so typing doesn't replace it.
            await Task.yield()
            guard !Task.isCancelled else { return }
            self.selection = TextSelection(insertionPoint: self.draft.endIndex)
        }
    }
}

// MARK: - CommentRow

/// One comment: avatar, author + time, text, and working like/dislike and
/// reply. The author (avatar/name) navigates to their channel.
private struct CommentRow: View {
    let comment: YouTubeComment
    let isLiked: Bool
    let isDisliked: Bool
    /// Whether the reply field is open under this comment.
    let isReplying: Bool
    let onLike: () -> Void
    let onDislike: () -> Void
    /// Opens the reply field; nil when the comment takes no replies.
    let onReply: (() -> Void)?
    let allowsActions: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            self.authorLink {
                self.avatar
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    self.authorLink {
                        Text(self.comment.author)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    if let publishedText = self.comment.publishedText {
                        Text(publishedText)
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                }

                Text(self.comment.text)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)

                HStack(spacing: 14) {
                    Button(action: self.onLike) {
                        HStack(spacing: 4) {
                            Image(systemName: self.isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                                .font(.system(size: 11))
                            if let likeCountText = self.comment.likeCountText, !likeCountText.isEmpty {
                                Text(likeCountText)
                                    .font(.system(size: 11))
                            }
                        }
                        .foregroundStyle(self.isLiked ? AnyShapeStyle(.red) : AnyShapeStyle(.tertiary))
                    }
                    .buttonStyle(.plain)
                    .disabled(!self.allowsActions || self.comment.likeAction == nil)
                    .accessibilityLabel(String(localized: "Like comment"))

                    Button(action: self.onDislike) {
                        Image(systemName: self.isDisliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                            .font(.system(size: 11))
                            .foregroundStyle(self.isDisliked ? AnyShapeStyle(.red) : AnyShapeStyle(.tertiary))
                    }
                    .buttonStyle(.plain)
                    .disabled(!self.allowsActions || self.comment.dislikeAction == nil)
                    .accessibilityLabel(String(localized: "Dislike comment"))

                    if let onReply = self.onReply {
                        Button(action: onReply) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrowshape.turn.up.left")
                                    .font(.system(size: 11))
                                Text("Reply", comment: "Button under a comment that opens a field to reply to it")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(self.isReplying ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!self.allowsActions)
                        .accessibilityLabel(String(localized: "Reply to comment"))
                    }
                }
                .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Wraps content in a channel link when the author's channel is known.
    @ViewBuilder
    private func authorLink(@ViewBuilder content: () -> some View) -> some View {
        if let channelId = self.comment.authorChannelId {
            NavigationLink(value: YouTubeRoute.channel(channelId: channelId)) {
                content()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            content()
        }
    }

    private var avatar: some View {
        CachedAsyncImage(
            url: self.comment.authorAvatarURL,
            targetSize: CGSize(width: 28, height: 28)
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Circle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "person.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
        }
        .frame(width: 28, height: 28)
        .clipShape(.circle)
    }
}

// MARK: - YouTubeChaptersSection

/// Watch-page chapters. The carousel hugs the cards, and the header collapses it.
struct YouTubeChaptersSection: View {
    let chapters: [YouTubeChapter]
    let isActiveChapter: (YouTubeChapter) -> Bool
    let canSeekToChapter: (YouTubeChapter) -> Bool
    let seekToChapter: (YouTubeChapter) -> Void

    @State private var isExpanded: Bool

    init(
        chapters: [YouTubeChapter],
        isActiveChapter: @escaping (YouTubeChapter) -> Bool,
        canSeekToChapter: @escaping (YouTubeChapter) -> Bool,
        seekToChapter: @escaping (YouTubeChapter) -> Void,
        initiallyExpanded: Bool = true
    ) {
        self.chapters = chapters
        self.isActiveChapter = isActiveChapter
        self.canSeekToChapter = canSeekToChapter
        self.seekToChapter = seekToChapter
        self._isExpanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                self.isExpanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Text("Chapters", comment: "Video chapters section header")
                        .font(.title3.bold())

                    Image(systemName: self.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            .accessibilityValue(
                self.isExpanded ? String(localized: "Showing") : String(localized: "Hidden")
            )

            if self.isExpanded {
                CarouselShelf(
                    accessibilityLabel: String(localized: "Video chapters"),
                    pageFraction: 0.82,
                    showsControls: true,
                    controlVerticalAlignment: .center,
                    contentInset: 0
                ) {
                    // Lazy so long chapter lists don't load every thumbnail up
                    // front. A lazy stack sizes its height from the cards it has
                    // built, so `ChapterCard` reserves both title lines to keep
                    // every card, and the hugged row, the same height.
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(self.chapters) { chapter in
                            Button {
                                self.seekToChapter(chapter)
                            } label: {
                                ChapterCard(chapter: chapter, isActive: self.isActiveChapter(chapter))
                            }
                            .buttonStyle(.interactiveRow)
                            .accessibilityLabel(
                                String(localized: "Jump to chapter: \(chapter.title)")
                            )
                            .disabled(!self.canSeekToChapter(chapter))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.chaptersSection)
    }
}

// MARK: - ChapterCard

private struct ChapterCard: View {
    let chapter: YouTubeChapter
    let isActive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            self.thumbnail
                .frame(width: 160, height: 90)
                .clipShape(.rect(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text(self.chapter.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)

                Text(self.chapter.timeText ?? Self.formatTime(self.chapter.startTime))
                    .font(.caption)
                    .foregroundStyle(self.isActive ? YouTubeWatchView.brandAccent : .secondary)
            }
        }
        .padding(8)
        .frame(width: 176, alignment: .leading)
        .background(self.isActive ? YouTubeWatchView.brandAccent.opacity(0.14) : Color.secondary.opacity(0.08), in: .rect(cornerRadius: 12))
        .contentShape(.rect(cornerRadius: 10))
    }

    private var thumbnail: some View {
        CachedAsyncImage(
            url: self.chapter.thumbnailURL,
            targetSize: CGSize(width: 192, height: 108)
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "text.append")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
        }
    }

    private static func formatTime(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(0, Int(seconds.rounded(.down)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - RelatedVideoRow

/// Compact related-rail row sized for the right column.
private struct RelatedVideoRow: View {
    let video: YouTubeVideo

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VideoThumbnailView(video: self.video)
                .frame(width: 140)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.video.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.video.channelName {
                    Text(channelName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let viewCountText = self.video.viewCountText {
                    Text(viewCountText)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - AccessibilityID Additions

extension AccessibilityID.YouTubeContent {
    static let watchSurface = "youtubeContent.watchSurface"
    static let chaptersSection = "youtubeContent.chaptersSection"
    static let commentsSection = "youtubeContent.commentsSection"
    static let commentField = "youtubeContent.commentField"
    static let commentPostButton = "youtubeContent.commentPostButton"
    static let subscribeButton = "youtubeContent.subscribeButton"
    static let watchMoveHere = "youtubeContent.watchMoveHere"
}
