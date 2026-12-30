import SwiftUI

struct YouTubeWatchCommentsSection: View {
    let comments: YouTubeCommentsModel
    let videoDuration: TimeInterval?
    let hasPersonalAccount: Bool
    let replyAuthor: (name: String, avatarURL: URL?)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Comments", comment: "Comments section header")
                .windowFont(.title3, weight: .bold)

            YouTubeWatchCommentComposer(comments: self.comments, hasPersonalAccount: self.hasPersonalAccount)

            if self.comments.comments.isEmpty, !self.comments.isLoading {
                Text("No comments yet.", comment: "Empty comments section")
                    .windowFont(.callout)
                    .foregroundStyle(.artworkSecondary)
            } else {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(self.comments.comments) { comment in
                        YouTubeCommentThread(
                            comment: comment,
                            comments: self.comments,
                            videoDuration: self.videoDuration,
                            allowsActions: self.hasPersonalAccount,
                            replyAuthor: self.replyAuthor
                        )
                    }
                }
            }

            if self.comments.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
            } else if self.comments.next != nil {
                self.loadMoreButton
            }
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.commentsSection)
    }

    private var loadMoreButton: some View {
        Button {
            Task {
                await self.comments.loadMore()
            }
        } label: {
            Text("Show more comments", comment: "Load more comments button")
                .windowFont(size: 12, weight: .semibold)
                .foregroundStyle(.artworkOnAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.artworkAccent, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
