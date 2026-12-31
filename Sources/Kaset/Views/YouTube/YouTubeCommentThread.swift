import SwiftUI

struct YouTubeCommentThread: View {
    let comment: YouTubeComment
    let comments: YouTubeCommentsModel
    let videoDuration: TimeInterval?
    let allowsActions: Bool
    let replyAuthor: (name: String, avatarURL: URL?)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsReplies = false
    @State private var replyTarget: YouTubeComment?
    @State private var replyDraft = ""

    private static let replyIndent: CGFloat = 38

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            self.rowWithReplyField(for: self.comment)

            if self.comment.repliesContinuation != nil {
                self.repliesToggle
            }

            if self.showsReplies {
                if self.comments.loadingReplies.contains(self.comment.id) {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.leading, Self.replyIndent)
                } else if let replies = self.comments.replies[self.comment.id] {
                    self.replyList(replies)
                }
            } else {
                let confirmed = self.comments.confirmedPostedReplies(inThread: self.comment.id)
                if !confirmed.isEmpty {
                    self.replyList(confirmed)
                }
            }

            if let posted = self.comments.postedReplies[self.comment.id], !posted.isEmpty {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(posted) { reply in
                        self.row(for: reply)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.leading, Self.replyIndent)
            }
        }
        .animation(self.reduceMotion ? nil : .easeOut(duration: 0.2), value: self.replyTarget?.id)
        .animation(self.reduceMotion ? nil : .easeOut(duration: 0.2), value: self.comments.postedReplies[self.comment.id]?.count)
    }

    private var repliesToggle: some View {
        Button {
            self.showsReplies.toggle()
            if self.showsReplies {
                Task {
                    await self.comments.loadReplies(for: self.comment)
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
            .foregroundStyle(.artworkSystemAccent)
        }
        .buttonStyle(.plain)
        .padding(.leading, Self.replyIndent)
    }

    private func replyList(_ replies: [YouTubeComment]) -> some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(replies) { reply in
                self.rowWithReplyField(for: reply)
            }
        }
        .padding(.leading, Self.replyIndent)
    }

    private func rowWithReplyField(for comment: YouTubeComment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            self.row(for: comment)

            if self.replyTarget?.id == comment.id {
                YouTubeCommentReplyField(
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
        YouTubeCommentRow(
            comment: comment,
            videoDuration: self.videoDuration,
            isLiked: self.comments.liked.contains(comment.id),
            isDisliked: self.comments.disliked.contains(comment.id),
            isReplying: self.replyTarget?.id == comment.id,
            onLike: {
                Task {
                    await self.comments.toggleLike(comment)
                }
            },
            onDislike: {
                Task {
                    await self.comments.toggleDislike(comment)
                }
            },
            onReply: comment.actions.replyParams == nil ? nil : {
                self.startReply(to: comment)
            },
            allowsActions: self.allowsActions,
            allowsReply: !self.isPostingReply
        )
    }

    private var isPostingReply: Bool {
        self.comments.postingReplyThreads.contains(self.comment.id)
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
            let posted = await self.comments.postReply(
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
