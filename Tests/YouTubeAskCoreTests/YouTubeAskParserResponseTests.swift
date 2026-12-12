import Foundation
import Testing
@testable import YouTubeAskCore

@Suite("YouTubeAsk parser responses")
struct YouTubeAskParserResponseTests {
    @Test("Preserves duplicate assistant messages")
    func preservesDuplicateAssistantMessages() throws {
        let duplicateMessage: YouTubeAskJSONValue = [
            "youChatTextMessageViewModel": [
                "text": ["content": "First assistant message"],
            ],
        ]
        let conversation = try YouTubeAskParser.parseConversation(from: YouTubeAskParserFixtures.conversationEnvelope(items: [
            duplicateMessage,
            duplicateMessage,
        ]))

        #expect(conversation.messages.map(\.text) == [
            "First assistant message",
            "First assistant message",
        ])
        #expect(conversation.suggestions.isEmpty)
    }

    @Test("Accepts messages only from confirmed YouChat response containers")
    func ignoresDecoyMessages() throws {
        let decoy: YouTubeAskJSONValue = [
            "youChatTextMessageViewModel": [
                "text": ["content": "YouChat-shaped decoy"],
            ],
        ]
        let envelope = try YouTubeAskParserFixtures.envelope([
            "youChatTextMessageViewModel": [
                "text": ["content": "Top-level decoy"],
            ],
            "items": [
                ["text": ["content": "Decoy text"]],
                ["genericMessageViewModel": ["text": ["content": "Generic decoy"]]],
                decoy,
            ],
            "onResponseReceivedCommands": [[
                "decoy": decoy,
                "appendContinuationItemsAction": [
                    "continuationItems": [
                        ["metadata": decoy],
                        ["youChatTextMessageViewModel": [
                            "text": ["content": "Confirmed message"],
                        ]],
                    ],
                ],
            ]],
        ])

        let conversation = try YouTubeAskParser.parseConversation(from: envelope)
        #expect(conversation.messages.map(\.text) == ["Confirmed message"])
    }

    @Test("Parses the confirmed list-mutation response container")
    func parsesConfirmedListMutationResponse() throws {
        var object = YouTubeAskParserFixtures.listMutationObject(insertItemSectionContent: [
            "contents": Self.confirmedListMutationContents,
            "insertByPositionInSection": [
                "position": "INSERTION_POSITION_LAST",
                "sectionTargetId": "fixture-response-section",
            ],
        ]).object
        object["frameworkUpdates"] = [
            "entityBatchUpdate": ["mutations": []],
        ]

        let conversation = try YouTubeAskParser.parseConversation(from: YouTubeAskParserFixtures.envelope(.object(object)))
        #expect(conversation.messages.map(\.text) == ["Synthetic summary response"])
        #expect(conversation.suggestions.map(\.label) == ["Continue"])
        #expect(conversation.suggestions.first?.command.continuation == "fixture-mutation-follow-up")
    }

    @Test("Rejects YouChat-shaped content in unsupported response containers")
    func rejectsUnsupportedResponseContainers() throws {
        let message: YouTubeAskJSONValue = [
            "youChatTextMessageViewModel": [
                "text": ["content": "Unsupported message"],
            ],
        ]
        let suggestion = YouTubeAskParserFixtures.chipItem([[
            "text": ["simpleText": "Unsupported suggestion"],
            "continuation": "fixture-unsupported-continuation",
        ]])
        let envelope = try YouTubeAskParserFixtures.envelope([
            "onResponseReceivedActions": [[
                "appendContinuationItemsAction": [
                    "continuationItems": [message, suggestion],
                ],
            ]],
            "onResponseReceivedCommands": [[
                "reloadContinuationItemsCommand": [
                    "continuationItems": [message, suggestion],
                ],
            ]],
        ])

        let conversation = try YouTubeAskParser.parseConversation(from: envelope)
        #expect(conversation.messages.isEmpty)
        #expect(conversation.suggestions.isEmpty)
    }

    @Test(
        "Fails closed on malformed or ambiguous supported response containers",
        arguments: YouTubeAskParserResponseTests.malformedResponseContainers
    )
    func malformedSupportedResponseContainersFailClosed(object: YouTubeAskJSONValue) throws {
        let envelope = try YouTubeAskParserFixtures.envelope(object)
        expectYouTubeAskError(.malformedWireResponse) {
            _ = try YouTubeAskParser.parseConversation(from: envelope)
        }
    }

    @Test("Sanitizes assistant text and preserves frame order")
    func sanitizesMessagesAcrossFrames() throws {
        let first = #"{"onResponseReceivedCommands":[{"appendContinuationItemsAction":{"continuationItems":[{"youChatTextMessageViewModel":{"text":{"content":"First https://placeholder.invalid/path"}}}]}}]}"#
        let second = #"{"onResponseReceivedCommands":[{"appendContinuationItemsAction":{"continuationItems":[{"youChatTextMessageViewModel":{"text":{"content":"Second"}}}]}}]}"#
        let envelope = try YouTubeAskWireDecoder.decode(Data("\(first)\n\(second)\n".utf8))

        let conversation = try YouTubeAskParser.parseConversation(from: envelope)
        #expect(conversation.messages.map(\.text) == [
            "First [link omitted]",
            "Second",
        ])
    }

    private static let confirmedListMutationContents: YouTubeAskJSONValue = [
        [
            "youChatItemViewModel": [
                "chatResponseStyle": "CHAT_RESPONSE_STYLE_DEFAULT",
                "text": [
                    "content": "Synthetic summary response",
                    "styleRuns": [[
                        "startIndex": 0,
                        "length": 9,
                        "weightLabel": "FONT_WEIGHT_MEDIUM",
                    ]],
                ],
                "transparentBackground": true,
            ],
        ],
        [
            "youChatItemViewModel": [
                "chatResponseStyle": "CHAT_RESPONSE_STYLE_DEFAULT",
                "videoResultsData": ["placeholder": true],
                "transparentBackground": true,
            ],
        ],
        YouTubeAskParserFixtures.chipItem([[
            "text": ["content": "Continue"],
            "continuation": "fixture-mutation-follow-up",
            "onClick": YouTubeAskParserFixtures.localListMutationCallback(visibleText: "Continue"),
        ]]),
    ]

    static let malformedResponseContainers: [YouTubeAskJSONValue] = [
        ["onResponseReceivedCommands": ["unexpected": true]],
        ["onResponseReceivedCommands": [["appendContinuationItemsAction": ["unexpected": true]]]],
        [
            "onResponseReceivedCommands": [],
            "onResponseReceivedCommand": [
                "listMutationCommand": [
                    "operations": ["operations": []],
                ],
            ],
        ],
        [
            "onResponseReceivedCommand": [
                "listMutationCommand": ["operations": ["unexpected": true]],
            ],
        ],
        YouTubeAskParserFixtures.listMutationObject(insertItemSectionContent: ["contents": []]),
        YouTubeAskParserFixtures.listMutationObject(insertItemSectionContent: [
            "contents": [],
            "insertByPositionInSection": [
                "position": "ITEM_SECTION_POSITION_START",
                "sectionTargetId": "fixture-response-section",
            ],
        ]),
        YouTubeAskParserFixtures.conversationObject(items: [[
            "youChatTextMessageViewModel": [
                "text": ["content": "Ambiguous message"],
            ],
            "youChatItemViewModel": [
                "chipsData": [
                    "chipData": [[
                        "text": ["simpleText": "Ambiguous suggestion"],
                        "continuation": "fixture-ambiguous-container-continuation",
                    ]],
                ],
            ],
        ]]),
    ]
}
