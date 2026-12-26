import SwiftUI

struct YouTubeWatchCommentsSection: View {
    let comments: YouTubeCommentsModel
    let videoDuration: TimeInterval?
    let hasPersonalAccount: Bool
    let author: YouTubeCommentAuthor

    private var visibleComments: [YouTubeComment] {
        self.comments.postedComments + self.comments.comments
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Comments", comment: "Comments section header")
                .font(.title3.bold())

            YouTubeWatchCommentComposer(comments: self.comments, author: self.author, hasPersonalAccount: self.hasPersonalAccount)

            if self.visibleComments.isEmpty, !self.comments.isLoading {
                Text("No comments yet.", comment: "Empty comments section")
                    .font(.callout)
                    .foregroundStyle(.artworkSecondary)
            } else {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(self.visibleComments) { comment in
                        YouTubeCommentThread(
                            comment: comment,
                            comments: self.comments,
                            videoDuration: self.videoDuration,
                            allowsActions: self.hasPersonalAccount,
                            author: self.author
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
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.artworkOnAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.artworkAccent, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
