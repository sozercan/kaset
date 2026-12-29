import Testing
@testable import YouTubeAskCore

@Suite("YouTube Ask watch footer command")
struct YouTubeAskWatchFooterCommandTests {
    @Test("Extracts the live footer chat-input command from an eligible watch panel")
    func watchPanelFooterChatInputCommand() throws {
        let chips = YouTubeAskParserFixtures.chipItem([
            ["text": ["simpleText": "Summarize the video"], "continuation": "fixture-summary-chip"],
            ["text": ["simpleText": "Recommend related content"], "continuation": "fixture-related-chip"],
        ])
        let command = YouTubeAskParserFixtures.freeTextCommand(
            continuation: "fixture-footer-free-text", clickTrackingParams: "fixture-footer-click"
        )
        let envelope = try YouTubeAskParserFixtures.envelope(["engagementPanels": [["engagementPanelSectionListRenderer": [
            "panelIdentifier": "PAyouchat", "content": chips, "footer": ["chatInputViewModel": ["sendUserQueryCommand": command]],
        ]]]])

        let parsedBootstrap = try YouTubeAskParser.parseBootstrap(from: envelope)
        let bootstrap = try #require(parsedBootstrap)

        #expect(bootstrap.panelCommand == nil)
        #expect(bootstrap.suggestions.map(\.label) == [
            "Summarize the video",
            "Recommend related content",
        ])
        #expect(bootstrap.freeTextCommand?.continuation == "fixture-footer-free-text")
        #expect(bootstrap.freeTextCommand?.clickTrackingParams == "fixture-footer-click")
    }
}
