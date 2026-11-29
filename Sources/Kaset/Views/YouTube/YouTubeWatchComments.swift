import SwiftUI

struct CommentThread: View {
    let comment: YouTubeComment
    let viewModel: YouTubeWatchViewModel
    let allowsActions: Bool
    let replyAuthor: (name: String, avatarURL: URL?)?

    @State private var showsReplies = false
    @State private var replyTarget: YouTubeComment?
    @State private var replyDraft = ""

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

    private func rowWithReplyField(for comment: YouTubeComment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            self.row(for: comment)

            if self.replyTarget?.id == comment.id {
                CommentReplyField(
                    draft: self.$replyDraft,
                    avatarURL: self.replyAuthor?.avatarURL,
                    isPosting: self.isPostingReply,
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
            allowsActions: self.allowsActions,
            allowsReply: !self.isPostingReply
        )
    }

    private var isPostingReply: Bool {
        self.viewModel.postingReplyThreads.contains(self.comment.id)
    }

    private var canPostReply: Bool {
        CommentReplyDraft.canPost(self.replyDraft, replyingTo: self.replyTarget)
    }

    private func startReply(to comment: YouTubeComment) {
        guard !self.isPostingReply else { return }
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
            if posted, self.replyTarget?.id == target.id, self.replyDraft == draft {
                self.cancelReply()
            }
        }
    }
}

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
                    tint: self.canPost ? PackageResourceLookup.brandAccent : nil,
                    in: Circle()
                )
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!self.canPost || self.isPosting)
            .accessibilityLabel(String(localized: "Post reply"))
        }
        .task {
            await Task.yield()
            guard !Task.isCancelled else { return }
            self.isFocused = true
            await Task.yield()
            guard !Task.isCancelled else { return }
            self.selection = TextSelection(insertionPoint: self.draft.endIndex)
        }
    }
}

private struct CommentRow: View {
    let comment: YouTubeComment
    let isLiked: Bool
    let isDisliked: Bool
    let isReplying: Bool
    let onLike: () -> Void
    let onDislike: () -> Void
    let onReply: (() -> Void)?
    let allowsActions: Bool
    let allowsReply: Bool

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
                        .disabled(!self.allowsActions || !self.allowsReply)
                        .accessibilityLabel(String(localized: "Reply to comment"))
                    }
                }
                .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .contain)
    }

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
