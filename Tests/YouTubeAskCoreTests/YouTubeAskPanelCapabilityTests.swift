import Testing
@testable import YouTubeAskCore

@Suite("YouTube Ask materialized capabilities")
struct YouTubeAskPanelCapabilityTests {
    private typealias Fixtures = YouTubeAskParserFixtures

    @Test("Extracts free text only from confirmed legacy panel items")
    func legacyPanelFreeTextCommand() throws {
        let envelope = try Fixtures.conversationEnvelope(items: [Self.item("fixture-panel-free-text", click: "fixture-panel-click")])
        let conversation = try YouTubeAskParser.parseConversation(from: envelope)

        #expect(conversation.freeTextCommand?.continuation == "fixture-panel-free-text")
        #expect(conversation.freeTextCommand?.clickTrackingParams == "fixture-panel-click")
    }

    @Test("Extracts free text from the confirmed singular list mutation")
    func mutationPanelFreeTextCommand() throws {
        let mutation = Fixtures.listMutationObject(insertItemSectionContent: [
            "contents": [Self.item("fixture-mutation-free-text")],
            "insertByPositionInSection": ["position": "INSERTION_POSITION_LAST", "sectionTargetId": "fixture-section"],
        ])
        let conversation = try YouTubeAskParser.parseConversation(from: Fixtures.envelope(mutation))

        #expect(conversation.freeTextCommand?.continuation == "fixture-mutation-free-text")
    }

    @Test("Rejects distinct materialized commands and ignores unconfirmed decoys")
    func ambiguityAndDecoyHandling() throws {
        let ambiguous = try Fixtures.conversationEnvelope(items: [
            Self.item("fixture-command-a", click: "fixture-click-a"), Self.item("fixture-command-b", click: "fixture-click-b"),
        ])
        expectYouTubeAskError(.ambiguousBootstrap) {
            _ = try YouTubeAskParser.parseConversation(from: ambiguous)
        }

        let decoy = try YouTubeAskParser.parseConversation(from: Fixtures.envelope(Self.item("fixture-decoy-command")))
        #expect(decoy.freeTextCommand == nil)
    }

    private static func item(_ continuation: String, click: String = "fixture-free-text-click") -> YouTubeAskJSONValue {
        let command = Fixtures.freeTextCommand(continuation: continuation, clickTrackingParams: click)
        return ["youChatItemViewModel": ["sendUserQueryCommand": command]]
    }
}
