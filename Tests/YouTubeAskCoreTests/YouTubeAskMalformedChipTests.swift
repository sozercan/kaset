import Foundation
import Testing
@testable import YouTubeAskCore

@Suite("YouTubeAsk malformed chips")
struct YouTubeAskMalformedChipTests {
    @Test(
        "Fails the entire chip set on decorated chips",
        arguments: YouTubeAskMalformedChipTests.decoratedChips
    )
    func decoratedChipsFailClosed(chip: YouTubeAskJSONValue) throws {
        let envelope = try YouTubeAskParserFixtures.conversationEnvelope(chips: [Self.validChip, chip])
        expectYouTubeAskError(.unsupportedChipDecorator) {
            _ = try YouTubeAskParser.parseConversation(from: envelope)
        }
    }

    @Test(
        "Fails the entire chip set on malformed chips",
        arguments: YouTubeAskMalformedChipTests.malformedChips
    )
    func malformedChipsFailClosed(chip: YouTubeAskJSONValue) throws {
        let envelope = try YouTubeAskParserFixtures.conversationEnvelope(chips: [Self.validChip, chip])
        expectYouTubeAskError(.malformedChip) {
            _ = try YouTubeAskParser.parseConversation(from: envelope)
        }
    }

    @Test("Rejects overlong chip labels and empty sanitized messages")
    func enforcesVisibleTextRules() throws {
        let oversizedLabel = String(repeating: "a", count: YouTubeAskLimits.maximumChipCharacters + 1)
        let oversized = try YouTubeAskParserFixtures.conversationEnvelope(chips: [[
            "text": ["simpleText": .string(oversizedLabel)],
            "continuation": "fixture-overlong-label-continuation",
        ]])
        expectYouTubeAskError(.malformedChip) {
            _ = try YouTubeAskParser.parseConversation(from: oversized)
        }

        let emptyMessage = try YouTubeAskParserFixtures.conversationEnvelope(items: [[
            "youChatTextMessageViewModel": [
                "text": ["content": "\u{0000}\u{0007}"],
            ],
        ]])
        expectYouTubeAskError(.malformedMessage) {
            _ = try YouTubeAskParser.parseConversation(from: emptyMessage)
        }
    }

    static let validChip: YouTubeAskJSONValue = [
        "text": ["simpleText": "Valid sibling"],
        "continuation": "fixture-valid-sibling-continuation",
    ]

    static let decoratedChips: [YouTubeAskJSONValue] = [
        [
            "text": ["simpleText": "Decorated"],
            "continuation": "fixture-decorated-continuation",
            "onClick": [
                "sendUserQueryCommand": ["placeholder": true],
            ],
        ],
        [
            "text": ["simpleText": "Alternative command"],
            "continuation": "fixture-root-continuation",
            "onClick": [
                "continuationCommand": [
                    "request": "CONTINUATION_REQUEST_TYPE_GET_PANEL",
                    "token": "fixture-alternative-continuation",
                ],
            ],
        ],
        [
            "text": ["simpleText": "Malformed callback"],
            "continuation": "fixture-malformed-callback-continuation",
            "onClick": "unsupported-callback",
        ],
        [
            "text": ["simpleText": "Multiple callbacks"],
            "continuation": "fixture-multiple-callback-continuation",
            "onClick": [
                "recordClickCommand": ["placeholder": true],
                "recordVisibilityCommand": ["placeholder": true],
            ],
        ],
        [
            "text": ["simpleText": "Unknown callback"],
            "continuation": "fixture-unknown-callback-continuation",
            "onClick": [
                "loadContinuationCommand": [
                    "continuationToken": "fixture-hidden-continuation",
                ],
            ],
        ],
        [
            "text": ["simpleText": "Visible suggestion"],
            "continuation": "fixture-mismatched-callback-continuation",
            "onClick": YouTubeAskParserFixtures.localListMutationCallback(
                visibleText: "Different suggestion"
            ),
        ],
        [
            "text": ["simpleText": "Unsafe loading callback"],
            "continuation": "fixture-unsafe-loading-continuation",
            "onClick": YouTubeAskParserFixtures.localListMutationCallback(
                visibleText: "Unsafe loading callback",
                loadingExtraFields: [
                    "sendUserQueryCommand": ["placeholder": true],
                ]
            ),
        ],
    ]

    static let malformedChips: [YouTubeAskJSONValue] = [
        [
            "text": ["simpleText": "Missing command"],
        ],
        [
            "text": [
                "content": "First representation",
                "simpleText": "Second representation",
            ],
            "continuation": "fixture-ambiguous-text-continuation",
        ],
    ]
}
