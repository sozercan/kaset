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

    @Test("An empty first page counts as loaded")
    func emptyFirstPage() async {
        self.client.commentsPages = ["first": YouTubeCommentsPage(comments: [])]
        let model = YouTubeCommentsModel(client: self.client, next: "first")
        #expect(!model.didLoadInitialPage)
        await model.loadInitialPageIfNeeded()
        #expect(model.didLoadInitialPage)
        #expect(model.comments.isEmpty)
    }

    @Test("Repeated comments within a page appear once")
    func pageDeduplication() async {
        self.client.commentsPages = ["first": YouTubeCommentsPage(comments: [Self.comment("a"), Self.comment("a"), Self.comment("b")])]
        let model = YouTubeCommentsModel(client: self.client, next: "first")
        await model.loadInitialPageIfNeeded()
        #expect(model.comments.map(\.id) == ["a", "b"])
    }

    @Test("Like and dislike are mutually exclusive and only change after the server accepts")
    func likeAndDislike() async {
        let model = YouTubeCommentsModel(client: self.client)
        let comment = Self.comment("a")

        await model.toggleLike(comment)
        await model.toggleDislike(comment)
        #expect(model.liked.isEmpty)
        #expect(model.disliked == ["a"])

        self.client.errors["commentAction"] = URLError(.timedOut)
        await model.toggleLike(comment)
        #expect(model.liked.isEmpty)
    }

    @Test("A posted reply shows until the server copy arrives with the thread's replies")
    func postedReplyIsReconciled() async {
        let thread = Self.comment("t", replies: "replies-t")
        let model = YouTubeCommentsModel(client: self.client)

        #expect(await model.postReply(text: " Thanks ", to: thread, inThread: thread, author: (name: "@me", avatarURL: nil)))
        #expect(model.postedReplies["t"]?.map(\.text) == ["Thanks"])

        self.client.commentsPages["replies-t"] = YouTubeCommentsPage(comments: [YouTubeComment(id: "r1", author: "@me", text: "Thanks")])
        await model.loadReplies(for: thread)
        #expect(model.replies["t"]?.map(\.id) == ["r1"])
        #expect(model.postedReplies["t"] == nil)
        #expect(self.client.calls("postReply") == ["postReply(Thanks,reply-t)"])
    }
}
