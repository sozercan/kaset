import SwiftUI

struct YouTubeCommentRow: View {
    let comment: YouTubeComment
    let videoDuration: TimeInterval?
    let rating: YouTubeRating?
    let isReplying: Bool
    let onRate: (YouTubeRating) -> Void
    let onReply: (() -> Void)?
    let allowsActions: Bool
    let allowsReply: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            self.authorLink {
                YouTubeCommentAvatar(url: self.comment.authorAvatarURL, size: 28, iconSize: 11)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    self.authorLink {
                        Text(self.comment.author)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.artworkPrimary)
                            .lineLimit(1)
                    }

                    if let publishedText = self.comment.publishedText {
                        Text(publishedText)
                            .font(.system(size: 11))
                            .foregroundStyle(.artworkTertiary)
                    }
                }

                YouTubeCommentText(text: self.comment.text, videoDuration: self.videoDuration)
                    .font(.system(size: 12))
                    .foregroundStyle(.artworkPrimary)

                HStack(spacing: 14) {
                    self.likeButton
                    self.dislikeButton
                    if let onReply = self.onReply {
                        self.replyButton(action: onReply)
                    }
                }
                .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var likeButton: some View {
        let isLiked = self.rating == .like
        return Button { self.onRate(.like) } label: {
            HStack(spacing: 4) {
                Image(systemName: isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.system(size: 11))
                if let likeCountText = self.comment.likeCountText, !likeCountText.isEmpty {
                    Text(likeCountText)
                        .font(.system(size: 11))
                }
            }
            .foregroundStyle(isLiked ? AnyShapeStyle(.red) : AnyShapeStyle(.artworkTertiary))
        }
        .buttonStyle(.plain)
        .disabled(!self.allowsActions || self.comment.actions.like == nil)
        .accessibilityLabel(String(localized: "Like comment"))
    }

    private var dislikeButton: some View {
        let isDisliked = self.rating == .dislike
        return Button { self.onRate(.dislike) } label: {
            Image(systemName: isDisliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                .font(.system(size: 11))
                .foregroundStyle(isDisliked ? AnyShapeStyle(.red) : AnyShapeStyle(.artworkTertiary))
        }
        .buttonStyle(.plain)
        .disabled(!self.allowsActions || self.comment.actions.dislike == nil)
        .accessibilityLabel(String(localized: "Dislike comment"))
    }

    private func replyButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "arrowshape.turn.up.left")
                    .font(.system(size: 11))
                Text("Reply", comment: "Button under a comment that opens a field to reply to it")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(self.isReplying ? AnyShapeStyle(.artworkSystemAccent) : AnyShapeStyle(.artworkTertiary))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!self.allowsActions || !self.allowsReply)
        .accessibilityLabel(String(localized: "Reply to comment"))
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
}
