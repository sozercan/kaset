import Foundation
import Testing
@testable import Kaset

@Suite("YouTube comments model", .serialized)
@MainActor
struct YouTubeCommentsModelTests {
    private let client = MockYouTubeClient()

    private static func comment(_ id: String, text: String = "Text", replies: String? = nil) -> YouTubeComment {
        YouTubeComment(
            id: id, author: "@\(id)", text: text,
            actions: .init(like: "like-\(id)", unlike: "unlike-\(id)", dislike: "dislike-\(id)", replyParams: "reply-\(id)"),
            repliesContinuation: replies
        )
    }

    @Test("Loads the first page once and pages with the continuation")
    func loadAndPage() async {
        self.client.commentsPages = [
            "first": YouTubeCommentsPage(comments: [Self.comment("a")], next: "second", createCommentParams: "create"),
            "second": YouTubeCommentsPage(comments: [Self.comment("b")]),
        ]
        let model = YouTubeCommentsModel(client: self.client, next: "first")

        await model.loadInitialPageIfNeeded()
        await model.loadInitialPageIfNeeded()
        await model.loadMore()

        #expect(model.comments.map(\.id) == ["a", "b"])
        #expect(model.canComment)
        #expect(model.next == nil)
        #expect(self.client.calls("comments") == ["comments(first)", "comments(second)"])
    }

    @Test("Like and dislike are mutually exclusive and only change after the server accepts")
    func likeAndDislike() async {
        let model = YouTubeCommentsModel(client: self.client)
        let comment = Self.comment("a")

        await model.toggleRating(.like, of: comment)
        await model.toggleRating(.dislike, of: comment)
        #expect(model.ratings == ["a": .dislike])

        self.client.errors["commentAction"] = URLError(.timedOut)
        await model.toggleRating(.like, of: comment)
        #expect(model.ratings == ["a": .dislike])
    }

    @Test("A posted reply shows until the server copy arrives with the thread's replies")
    func postedReplyIsReconciled() async {
        let thread = Self.comment("t", replies: "replies-t")
        let model = YouTubeCommentsModel(client: self.client)

        #expect(await model.postReply(text: " Thanks ", to: thread, inThread: thread, author: .init(name: "@me")))
        #expect(model.postedReplies["t"]?.map(\.text) == ["Thanks"])

        self.client.commentsPages["replies-t"] = YouTubeCommentsPage(comments: [YouTubeComment(id: "r1", author: "@me", text: "Thanks", isMine: true)])
        await model.loadReplies(for: thread)
        #expect(model.replies["t"]?.map(\.id) == ["r1"])
        #expect(model.postedReplies["t"] == [])
        #expect(self.client.calls("postReply") == ["postReply(Thanks,reply-t)"])
    }

    @Test("A reply from an account without a handle is not shown twice, and the same words from someone else are not ours")
    func postedReplyWithoutHandle() async {
        let thread = Self.comment("t", replies: "replies-t")
        let model = YouTubeCommentsModel(client: self.client)
        #expect(await model.postReply(text: "Thanks", to: thread, inThread: thread, author: .init(name: "Someone")))

        self.client.commentsPages["replies-t"] = YouTubeCommentsPage(comments: [
            Self.comment("other", text: "Thanks"), YouTubeComment(id: "mine", author: "Another Name", text: "Thanks", isMine: true),
        ])
        await model.loadReplies(for: thread)
        #expect(model.postedReplies["t"] == [])
        #expect(model.confirmedPostedReplies(inThread: "t").map(\.id) == ["mine"])
    }

    @Test("A new comment shows at once and gives way to the server copy when a page brings it")
    func postedCommentIsShown() async {
        self.client.commentsPages = [
            "first": YouTubeCommentsPage(comments: [Self.comment("a", text: "Hello")], next: "second", createCommentParams: "create"),
            "second": YouTubeCommentsPage(comments: [YouTubeComment(id: "mine", author: "Someone", text: "Hello", isMine: true)]),
        ]
        let model = YouTubeCommentsModel(client: self.client, next: "first")
        await model.loadInitialPageIfNeeded()

        #expect(await model.post(text: " Hello ", author: .init(name: "Someone")))
        #expect(model.postedComments.map(\.text) == ["Hello"])
        #expect(model.comments.map(\.id) == ["a"])

        await model.loadMore()
        #expect(model.postedComments.isEmpty)
        #expect(model.comments.map(\.id) == ["a", "mine"])

        self.client.errors["postComment"] = URLError(.timedOut)
        #expect(await !model.post(text: "Lost", author: .init()))
        #expect(model.postedComments.isEmpty)
    }
}
