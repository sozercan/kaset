import Foundation
import Testing
@testable import Kaset

@Suite("YouTube Ask view model", .serialized)
@MainActor
struct YouTubeAskViewModelTests {
    private let client = MockYouTubeClient()

    private func expanded(_ labels: [String] = ["Summarize"], freeText: Bool = false) async -> YouTubeAskViewModel {
        let viewModel = YouTubeAskViewModel(videoID: "fixture-video", client: self.client)
        viewModel.seed(YouTubeAskFixtures.bootstrap(labels, freeText: freeText))
        viewModel.setExpanded(true)
        await Self.settle(viewModel)
        return viewModel
    }

    private static func settle(_ viewModel: YouTubeAskViewModel) async {
        for _ in 0 ..< 200 where viewModel.isBusy {
            await Task.yield()
        }
    }

    @Test("Expanding prepares the conversation once and exposes suggestions")
    func expandPrepares() async {
        let viewModel = await self.expanded(["A", "B"])

        #expect(viewModel.isAvailable)
        #expect(viewModel.suggestions.map(\.text) == ["A", "B"])
        viewModel.setExpanded(false)
        viewModel.setExpanded(true)
        await Self.settle(viewModel)
        #expect(self.client.calls("askLoad").count == 1)
    }

    @Test("Selecting a suggestion shows the user turn, then the reply and an announcement")
    func selectSuggestion() async throws {
        let viewModel = await self.expanded()
        self.client.askConversation = YouTubeAskFixtures.conversation(["Next"], messages: [
            YouTubeAskMessage(role: .user, text: "Summarize"), YouTubeAskMessage(role: .assistant, text: "Answer"),
        ])

        try viewModel.selectSuggestion(id: #require(viewModel.suggestions.first?.id))
        #expect(viewModel.messages.map(\.text) == ["Summarize"])
        #expect(viewModel.isBusy)
        await Self.settle(viewModel)

        #expect(viewModel.messages.map(\.text) == ["Summarize", "Answer"])
        #expect(viewModel.accessibilityAnnouncement?.kind == .responseReady)
    }

    @Test("Free text requires a valid input and an available command")
    func freeTextSubmission() async {
        let withoutFreeText = await self.expanded()
        withoutFreeText.inputText = "Question?"
        #expect(!withoutFreeText.canSubmitInput)

        let viewModel = await self.expanded(freeText: true)
        viewModel.inputText = "   "
        #expect(!viewModel.canSubmitInput)
        viewModel.inputText = "What happens next?"
        #expect(viewModel.canSubmitInput)

        viewModel.submitInput(playerOffsetMilliseconds: 1500)
        await Self.settle(viewModel)
        #expect(viewModel.inputText.isEmpty)
        #expect(self.client.calls("askSubmit") == ["askSubmit(What happens next?,1500)"])
    }

    @Test("A failed turn discards opaque state and requires a new chat, which recovers")
    func failureRequiresNewChat() async throws {
        let viewModel = await self.expanded()
        self.client.errors["askSelect"] = YouTubeAskClientError.rateLimited

        try viewModel.selectSuggestion(id: #require(viewModel.suggestions.first?.id))
        await Self.settle(viewModel)
        #expect(viewModel.messages.map(\.text) == ["Summarize"])
        #expect(viewModel.canStartNewChat)
        #expect(viewModel.presentationError != nil)
        #expect(viewModel.suggestions.isEmpty)

        self.client.watchPages = [YouTubeWatchPage(data: .empty, askBootstrap: YouTubeAskFixtures.bootstrap(["Fresh"]))]
        viewModel.startNewChat()
        await Self.settle(viewModel)
        #expect(viewModel.messages.isEmpty)
        #expect(!viewModel.canStartNewChat)
        #expect(viewModel.suggestions.map(\.text) == ["Fresh"])
        #expect(viewModel.accessibilityAnnouncement?.kind == .newChatReady)
    }

    @Test("A new chat that cannot be prepared keeps the current one, unless the session behind it is gone")
    func failedNewChat() async throws {
        let viewModel = await self.expanded(freeText: true)
        self.client.askConversation = YouTubeAskFixtures.conversation(["Next"], messages: [YouTubeAskMessage(role: .user, text: "Summarize")], freeText: true)
        try viewModel.selectSuggestion(id: #require(viewModel.suggestions.first?.id))
        await Self.settle(viewModel)

        self.client.errors["watchPage"] = YouTubeAskClientError.unavailable
        viewModel.startNewChat()
        #expect(viewModel.activity == .preparing)
        #expect(viewModel.messages.map(\.text) == ["Summarize"])
        #expect(!viewModel.acceptsFreeTextInput)
        await Self.settle(viewModel)
        #expect(viewModel.presentationError == .preparation)
        #expect(viewModel.suggestions.map(\.text) == ["Next"])
        #expect(viewModel.acceptsFreeTextInput)

        self.client.errors["watchPage"] = YouTubeAskClientError.sessionChanged
        viewModel.startNewChat()
        await Self.settle(viewModel)
        #expect(viewModel.messages.map(\.text) == ["Summarize"])
        #expect(viewModel.suggestions.isEmpty)
        #expect(!viewModel.acceptsFreeTextInput)
        #expect(viewModel.canStartNewChat)
    }

    @Test("Cancel and discard clears all state")
    func cancelAndDiscard() async {
        let viewModel = await self.expanded()
        viewModel.cancelAndDiscard()

        #expect(!viewModel.isAvailable)
        #expect(!viewModel.isExpanded)
        #expect(viewModel.suggestions.isEmpty)
    }
}
