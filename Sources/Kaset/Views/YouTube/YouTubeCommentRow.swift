import SwiftUI

struct YouTubeCommentRow: View {
    let comment: YouTubeComment
    let videoDuration: TimeInterval?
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
                YouTubeCommentAvatar(url: self.comment.authorAvatarURL, size: 28, iconSize: 11)
            }
            .accessibilityHidden(true)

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
        Button(action: self.onLike) {
            HStack(spacing: 4) {
                Image(systemName: self.isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.system(size: 11))
                if let likeCountText = self.comment.likeCountText, !likeCountText.isEmpty {
                    Text(likeCountText)
                        .font(.system(size: 11))
                }
            }
            .foregroundStyle(self.isLiked ? AnyShapeStyle(.red) : AnyShapeStyle(.artworkTertiary))
        }
        .buttonStyle(.plain)
        .disabled(!self.allowsActions || self.comment.actions.like == nil)
        .accessibilityLabel(String(localized: "Like comment"))
        .accessibilityValue(self.comment.likeCountText ?? "")
        .accessibilityAddTraits(self.isLiked ? .isSelected : [])
    }

    private var dislikeButton: some View {
        Button(action: self.onDislike) {
            Image(systemName: self.isDisliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                .font(.system(size: 11))
                .foregroundStyle(self.isDisliked ? AnyShapeStyle(.red) : AnyShapeStyle(.artworkTertiary))
        }
        .buttonStyle(.plain)
        .disabled(!self.allowsActions || self.comment.actions.dislike == nil)
        .accessibilityLabel(String(localized: "Dislike comment"))
        .accessibilityAddTraits(self.isDisliked ? .isSelected : [])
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
