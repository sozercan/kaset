import Foundation
import Testing
@testable import Kaset

@Suite("YouTubeCommentsParser replies", .tags(.parser))
struct YouTubeCommentReplyParserTests {
    @Test("Reads reply params, and a reply's mention, from the toolbar surface")
    func readsReplyParamsAndMention() throws {
        let mention: JSON = ["runs": [
            ["navigationEndpoint": ["browseEndpoint": ["browseId": "UCauthor"]], "text": " @author"],
            ["text": " "],
        ]]
        let topLevel = try #require(Self.page(surface: ["replyCommand": Self.replyCommand(editableText: nil)]).comments.first)
        let reply = try #require(Self.page(surface: ["replyCommand": Self.replyCommand(editableText: mention)]).comments.first)
        let closed = try #require(Self.page(surface: [:]).comments.first)

        #expect(topLevel.actions.replyParams == "reply-params")
        #expect(topLevel.actions.replyMention == nil)
        #expect(reply.actions.replyParams == "reply-params")
        #expect(reply.actions.replyMention == "@author")
        #expect(closed.actions.replyParams == nil)
        #expect(closed.actions.replyMention == nil)
    }

    private static func replyCommand(editableText: JSON?) -> JSON {
        var dialog: [String: JSON] = [
            "placeholderText": ["runs": [["text": "Add a reply..."]]],
            "replyButton": ["buttonRenderer": ["serviceEndpoint": [
                "createCommentReplyEndpoint": ["createReplyParams": "reply-params"],
            ]]],
        ]
        dialog["editableText"] = editableText
        return ["innertubeCommand": ["createCommentReplyDialogEndpoint": [
            "dialog": ["commentReplyDialogRenderer": .object(dialog)],
        ]]]
    }

    private static func page(surface: JSON) -> YouTubeCommentsPage {
        YouTubeCommentsParser.parse([
            "frameworkUpdates": ["entityBatchUpdate": ["mutations": [
                ["entityKey": "key-c1", "payload": ["commentEntityPayload": [
                    "properties": ["commentId": "c1", "content": ["content": "Text"]],
                    "author": ["displayName": "@author"],
                ]]],
                ["entityKey": "key-s1", "payload": ["engagementToolbarSurfaceEntityPayload": surface]],
            ]]],
            "onResponseReceivedEndpoints": [["appendContinuationItemsAction": ["continuationItems": [
                ["commentViewModel": ["commentId": "c1", "commentKey": "key-c1", "toolbarSurfaceKey": "key-s1"]],
            ]]]],
        ])
    }
}
