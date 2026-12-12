import Foundation
import Testing
@testable import YouTubeAskCore

@Suite("YouTubeAsk strict parser")
struct YouTubeAskParserTests {
    @Test("Parses only the eligible YouChat watch panel")
    func parsesEligibleBootstrap() throws {
        let envelope = try YouTubeAskTestFixture.envelope("YouTubeAskEligibleNext")
        let parsedBootstrap = try YouTubeAskParser.parseBootstrap(from: envelope)
        let bootstrap = try #require(parsedBootstrap)

        #expect(bootstrap.panelCommand?.continuation == "fixture-panel-continuation")
        #expect(bootstrap.suggestions.map(\.label) == [
            "Explain this video",
            "Résumer les points clés",
        ])
        #expect(bootstrap.suggestions.map(\.command.continuation) == [
            "fixture-chip-continuation-a",
            "fixture-chip-continuation-b",
        ])
        #expect(bootstrap.panelCommand?.continuation != "fixture-query-continuation")
        #expect(bootstrap.freeTextCommand?.continuation == "fixture-free-text-continuation")
        #expect(
            bootstrap.freeTextCommand?.clickTrackingParams
                == "fixture-free-text-click-tracking"
        )
    }

    @Test("Rejects unrelated AI panels and decoy YouChat-shaped content")
    func rejectsIneligibleBootstrap() throws {
        let bootstrap = try YouTubeAskParser.parseBootstrap(
            from: YouTubeAskTestFixture.envelope("YouTubeAskIneligibleNext")
        )
        #expect(bootstrap == nil)
    }

    @Test("Excludes sendUserQueryCommand continuations from bootstrap selection")
    func excludesSendUserQueryCommand() throws {
        let envelope = try YouTubeAskParserFixtures.envelope([
            "engagementPanels": [[
                "panelIdentifier": "PAyouchat",
                "sendUserQueryCommand": [
                    "continuationCommand": [
                        "request": "CONTINUATION_REQUEST_TYPE_GET_PANEL",
                        "token": "fixture-query-only-continuation",
                    ],
                ],
                "youChatItemViewModel": [
                    "chipsData": [
                        "chipData": [[
                            "text": ["simpleText": "Safe suggestion"],
                            "continuation": "fixture-chip-only-continuation",
                        ]],
                    ],
                ],
            ]],
        ])

        let parsedBootstrap = try YouTubeAskParser.parseBootstrap(from: envelope)
        let bootstrap = try #require(parsedBootstrap)
        #expect(bootstrap.panelCommand == nil)
        #expect(bootstrap.suggestions.count == 1)
    }

    @Test("Fails closed on distinct bootstrap commands but permits repeated identical commands")
    func bootstrapAmbiguity() throws {
        let ambiguous = try YouTubeAskParserFixtures.envelope(YouTubeAskParserFixtures.bootstrapObject(tokens: [
            "fixture-panel-continuation-a",
            "fixture-panel-continuation-b",
        ]))
        expectYouTubeAskError(.ambiguousBootstrap) {
            _ = try YouTubeAskParser.parseBootstrap(from: ambiguous)
        }

        let repeated = try YouTubeAskParserFixtures.envelope(YouTubeAskParserFixtures.bootstrapObject(tokens: [
            "fixture-panel-continuation-a",
            "fixture-panel-continuation-a",
        ]))
        let parsedBootstrap = try YouTubeAskParser.parseBootstrap(from: repeated)
        let bootstrap = try #require(parsedBootstrap)
        #expect(bootstrap.panelCommand?.continuation == "fixture-panel-continuation-a")
    }

    @Test("Keeps direct chips when panel bootstrap commands are ambiguous")
    func directChipsSurvivePanelCommandAmbiguity() throws {
        let envelope = try YouTubeAskParserFixtures.envelope([
            "engagementPanels": [[
                "panelIdentifier": "PAyouchat",
                "commands": [
                    [
                        "continuationCommand": [
                            "request": "CONTINUATION_REQUEST_TYPE_GET_PANEL",
                            "token": "fixture-panel-continuation-a",
                        ],
                    ],
                    [
                        "continuationCommand": [
                            "request": "CONTINUATION_REQUEST_TYPE_GET_PANEL",
                            "token": "fixture-panel-continuation-b",
                        ],
                    ],
                ],
                "content": [
                    "youChatItemViewModel": [
                        "chipsData": [
                            "chipData": [[
                                "text": ["simpleText": "Direct suggestion"],
                                "continuation": "fixture-direct-continuation",
                            ]],
                        ],
                    ],
                ],
            ]],
        ])

        let parsedBootstrap = try YouTubeAskParser.parseBootstrap(from: envelope)
        let bootstrap = try #require(parsedBootstrap)
        #expect(bootstrap.panelCommand == nil)
        #expect(bootstrap.suggestions.map(\.label) == ["Direct suggestion"])
        #expect(bootstrap.suggestions.first?.command.continuation == "fixture-direct-continuation")
    }

    @Test("Extracts chips only from supported YouChat continuation-item containers")
    func strictChipPath() throws {
        let decoy: YouTubeAskJSONValue = [
            "youChatItemViewModel": [
                "chipsData": [
                    "chipData": [[
                        "text": ["simpleText": "Decoy"],
                        "continuation": "fixture-decoy-continuation",
                        "onClick": ["sendUserQueryCommand": ["placeholder": true]],
                    ]],
                ],
            ],
        ]
        let accepted: YouTubeAskJSONValue = [
            "youChatItemViewModel": [
                "chipsData": [
                    "chipData": [[
                        "text": ["simpleText": "Accepted"],
                        "continuation": "fixture-accepted-continuation",
                    ]],
                ],
            ],
        ]
        let envelope = try YouTubeAskParserFixtures.envelope([
            "decoy": decoy,
            "items": [decoy],
            "onResponseReceivedCommands": [[
                "decoy": decoy,
                "appendContinuationItemsAction": [
                    "decoy": decoy,
                    "continuationItems": [
                        ["metadata": decoy],
                        accepted,
                    ],
                ],
            ]],
        ])

        let conversation = try YouTubeAskParser.parseConversation(from: envelope)
        #expect(conversation.suggestions.map(\.label) == ["Accepted"])
        #expect(conversation.suggestions.first?.command.continuation == "fixture-accepted-continuation")
    }

    @Test("Deduplicates exact chips while preserving first occurrence and order")
    func deduplicatesExactChips() throws {
        let conversation = try YouTubeAskParser.parseConversation(
            from: YouTubeAskTestFixture.envelope("YouTubeAskInitialPanel")
        )

        #expect(conversation.suggestions.map(\.label) == ["Ask a follow-up"])
        #expect(conversation.suggestions.map(\.command.continuation) == [
            "fixture-follow-up-continuation",
        ])
    }

    @Test("Rejects the same sanitized chip label with a different continuation")
    func rejectsAmbiguousChipLabel() {
        expectYouTubeAskError(.malformedChip) {
            _ = try YouTubeAskParser.parseConversation(
                from: YouTubeAskTestFixture.envelope("YouTubeAskConversation")
            )
        }
    }

    @Test("Accepts the observed local list-mutation callback without executing it")
    func acceptsObservedOnClickListMutation() throws {
        let envelope = try YouTubeAskParserFixtures.envelope([
            "engagementPanels": [[
                "panelIdentifier": "PAyouchat",
                "content": [
                    "youChatItemViewModel": [
                        "chipsData": [
                            "chipData": [[
                                "text": ["simpleText": "Supported suggestion"],
                                "continuation": "fixture-supported-continuation",
                                "onClick": YouTubeAskParserFixtures.localListMutationCallback(
                                    visibleText: "Supported suggestion"
                                ),
                            ]],
                        ],
                    ],
                ],
            ]],
        ])

        let parsedBootstrap = try YouTubeAskParser.parseBootstrap(from: envelope)
        let bootstrap = try #require(parsedBootstrap)
        #expect(bootstrap.suggestions.map(\.label) == ["Supported suggestion"])
        #expect(bootstrap.suggestions.first?.command.continuation == "fixture-supported-continuation")
    }
}
