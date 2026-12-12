import Foundation
@testable import YouTubeAskCore

extension YouTubeAskParserTests {
    static func localListMutationCallback(
        visibleText: String,
        loadingExtraFields: [String: YouTubeAskJSONValue] = [:]
    ) -> YouTubeAskJSONValue {
        var loadingView: [String: YouTubeAskJSONValue] = [
            "animation": Self.loadingAnimation(resource: "fixture-light-animation"),
            "darkThemeAnimation": Self.loadingAnimation(resource: "fixture-dark-animation"),
            "loadingAnimationA11yLabel": "Loading response",
            "targetId": "fixture-loading-target",
        ]
        loadingView.merge(loadingExtraFields) { _, newValue in newValue }

        return [
            "clickTrackingParams": "fixture-tracking-placeholder",
            "listMutationCommand": [
                "operations": [
                    "operations": [[
                        "insertItemSectionContent": [
                            "contents": [
                                [
                                    "chatUserTurnViewModel": [
                                        "backgroundStyle": "CHAT_USER_TURN_BACKGROUND_STYLE_DEFAULT",
                                        "text": .string(visibleText),
                                    ],
                                ],
                                ["chatLoadingViewModel": .object(loadingView)],
                            ],
                            "insertByPositionInSection": [
                                "position": "ITEM_SECTION_POSITION_END",
                                "sectionTargetId": "fixture-section-target",
                            ],
                        ],
                    ]],
                    "scrollConfig": Self.scrollConfig,
                ],
            ],
        ]
    }

    private static let scrollConfig: YouTubeAskJSONValue = [
        "scrollToItem": [
            "item": [
                "itemTargetId": "fixture-item-target",
                "sectionTargetId": "fixture-section-target",
            ],
            "scrollPosition": "SCROLL_POSITION_BOTTOM",
        ],
    ]

    private static func loadingAnimation(resource: String) -> YouTubeAskJSONValue {
        [
            "lottieAnimationViewModel": [
                "loop": true,
                "trustedAnimationUrl": [
                    "privateDoNotAccessOrElseTrustedResourceUrlWrappedValue": .string(resource),
                ],
            ],
        ]
    }

    static func bootstrapObject(tokens: [String]) -> YouTubeAskJSONValue {
        [
            "engagementPanels": [[
                "panelIdentifier": "PAyouchat",
                "commands": .array(tokens.map { token in
                    [
                        "continuationCommand": [
                            "request": "CONTINUATION_REQUEST_TYPE_GET_PANEL",
                            "token": .string(token),
                        ],
                    ]
                }),
            ]],
        ]
    }

    static func eligiblePanel(
        chips: [(label: String, continuation: String)],
        freeTextCommand: YouTubeAskJSONValue = .null
    ) -> YouTubeAskJSONValue {
        var viewModel: [String: YouTubeAskJSONValue] = [
            "chipsData": [
                "chipData": .array(chips.map { chip in
                    [
                        "text": ["simpleText": .string(chip.label)],
                        "continuation": .string(chip.continuation),
                    ]
                }),
            ],
        ]
        if freeTextCommand != .null {
            viewModel["sendUserQueryCommand"] = freeTextCommand
        }
        return [
            "panelIdentifier": "PAyouchat",
            "youChatItemViewModel": .object(viewModel),
        ]
    }

    static func freeTextCommand(
        continuation: String,
        clickTrackingParams: String = "fixture-free-text-click"
    ) -> YouTubeAskJSONValue {
        [
            "innertubeCommand": [
                "clickTrackingParams": .string(clickTrackingParams),
                "continuationCommand": [
                    "request": "CONTINUATION_REQUEST_TYPE_GET_PANEL",
                    "token": .string(continuation),
                ],
            ],
        ]
    }

    static func chipItem(_ chips: [YouTubeAskJSONValue]) -> YouTubeAskJSONValue {
        [
            "youChatItemViewModel": [
                "chipsData": [
                    "chipData": .array(chips),
                ],
            ],
        ]
    }

    static func conversationObject(items: [YouTubeAskJSONValue]) -> YouTubeAskJSONValue {
        [
            "onResponseReceivedCommands": [[
                "appendContinuationItemsAction": [
                    "continuationItems": .array(items),
                ],
            ]],
        ]
    }

    static func listMutationObject(insertItemSectionContent: YouTubeAskJSONValue) -> YouTubeAskJSONValue {
        [
            "onResponseReceivedCommand": [
                "listMutationCommand": [
                    "operations": [
                        "operations": [[
                            "insertItemSectionContent": insertItemSectionContent,
                        ]],
                    ],
                ],
            ],
        ]
    }

    static func conversationEnvelope(chips: [YouTubeAskJSONValue]) throws -> YouTubeAskWireEnvelope {
        try self.conversationEnvelope(items: [self.chipItem(chips)])
    }

    static func conversationEnvelope(items: [YouTubeAskJSONValue]) throws -> YouTubeAskWireEnvelope {
        try self.envelope(self.conversationObject(items: items))
    }

    static func envelope(_ object: YouTubeAskJSONValue) throws -> YouTubeAskWireEnvelope {
        try YouTubeAskWireDecoder.decode(object.encoded())
    }
}
