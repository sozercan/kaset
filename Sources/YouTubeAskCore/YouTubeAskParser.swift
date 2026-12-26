import Foundation

package enum YouTubeAskParser {
    private static let panelMarkerKeys: Set<String> = ["identifier", "panelId", "panelIdentifier", "targetId"]
    private static let panelMarkerValues: Set<String> = ["PAyouchat", "engagement-panel-youchat"]

    package static func parseBootstrap(from envelope: YouTubeAskWireEnvelope) throws -> YouTubeAskParsedBootstrap? {
        var panels: [YouTubeAskJSONValue] = []
        envelope.roots.forEach { Self.collectPanels(in: $0, into: &panels) }
        guard !panels.isEmpty else { return nil }

        var continuations: [String] = []
        var canonical: YouTubeAskParsedBootstrap?
        for panel in panels {
            var content = YouTubeAskContent()
            try content.collectBootstrap(in: panel, insideUserQuery: false)
            continuations += content.continuations
            let freeText = try YouTubeAskContent.unambiguous(content.freeTextCommands)
            let suggestions = try YouTubeAskContent.deduplicated(content.suggestions)
            guard !suggestions.isEmpty || freeText != nil else { continue }
            if let existing = canonical {
                guard existing.suggestions.map(\.label) == suggestions.map(\.label) else {
                    throw YouTubeAskCoreError.malformedChip
                }
                guard existing.freeTextCommand == nil, freeText != nil else { continue }
            }
            canonical = YouTubeAskParsedBootstrap(panelCommand: nil, freeTextCommand: freeText, suggestions: suggestions)
        }

        let isAmbiguous = continuations.contains { $0 != continuations.first }
        if isAmbiguous, canonical == nil {
            throw YouTubeAskCoreError.ambiguousBootstrap
        }
        let panelCommand = isAmbiguous ? nil : continuations.first.map(YouTubeAskContinuationCommand.init)
        guard canonical != nil || panelCommand != nil else { return nil }
        return YouTubeAskParsedBootstrap(
            panelCommand: panelCommand,
            freeTextCommand: canonical?.freeTextCommand,
            suggestions: canonical?.suggestions ?? []
        )
    }

    package static func parseConversation(from envelope: YouTubeAskWireEnvelope) throws -> YouTubeAskParsedConversation {
        var content = YouTubeAskContent()
        for root in envelope.roots {
            for response in root.isArray ? root.array : [root] where response.isObject {
                try Self.parseResponse(response, into: &content)
            }
        }
        return try YouTubeAskParsedConversation(
            messages: content.messages,
            suggestions: YouTubeAskContent.deduplicated(content.suggestions),
            freeTextCommand: YouTubeAskContent.unambiguous(content.freeTextCommands)
        )
    }

    private static func collectPanels(in value: YouTubeAskJSONValue, into panels: inout [YouTubeAskJSONValue]) {
        if case let .object(object) = value {
            if object.contains(where: { Self.panelMarkerKeys.contains($0.key) && Self.isPanelMarker($0.value) }) {
                panels.append(value)
                return
            }
            for key in object.keys.sorted() {
                guard let nested = object[key] else { continue }
                if key == "PAyouchat" {
                    panels.append(nested)
                } else {
                    Self.collectPanels(in: nested, into: &panels)
                }
            }
        }
        value.array.forEach { Self.collectPanels(in: $0, into: &panels) }
    }

    private static func isPanelMarker(_ value: YouTubeAskJSONValue) -> Bool {
        value.stringValue.map(self.panelMarkerValues.contains) ?? false
    }

    private static func parseResponse(
        _ response: YouTubeAskJSONValue,
        into content: inout YouTubeAskContent
    ) throws {
        let legacy = response["onResponseReceivedCommands"]
        let mutation = response["onResponseReceivedCommand"]
        guard legacy == nil || mutation == nil else { throw YouTubeAskCoreError.malformedWireResponse }
        if let legacy {
            try Self.parseLegacyCommands(legacy, into: &content)
        }
        if let mutation {
            try Self.parseMutationCommand(mutation, into: &content)
        }
    }

    private static func parseLegacyCommands(
        _ value: YouTubeAskJSONValue,
        into content: inout YouTubeAskContent
    ) throws {
        guard value.isArray else { throw YouTubeAskCoreError.malformedWireResponse }
        for command in value.array {
            guard command.isObject else { throw YouTubeAskCoreError.malformedWireResponse }
            guard let action = command["appendContinuationItemsAction"] else { continue }
            guard let items = action["continuationItems"], items.isArray else {
                throw YouTubeAskCoreError.malformedWireResponse
            }
            try items.array.forEach { try content.collectItem($0) }
        }
    }

    private static func parseMutationCommand(
        _ value: YouTubeAskJSONValue,
        into content: inout YouTubeAskContent
    ) throws {
        guard value.isObject else { throw YouTubeAskCoreError.malformedWireResponse }
        guard let mutation = value["listMutationCommand"] else { return }
        guard let operations = mutation["operations"]?["operations"], operations.isArray else {
            throw YouTubeAskCoreError.malformedWireResponse
        }
        for operation in operations.array {
            guard operation.isObject else { throw YouTubeAskCoreError.malformedWireResponse }
            guard let insertion = operation["insertItemSectionContent"] else { continue }
            guard let fields = insertion.exactly(["contents", "insertByPositionInSection"]),
                  let items = fields["contents"], items.isArray,
                  let placement = fields["insertByPositionInSection"]?.exactly(["position", "sectionTargetId"]),
                  placement["position"]?.stringValue == "INSERTION_POSITION_LAST",
                  placement["sectionTargetId"]?.isNonemptyString == true
            else { throw YouTubeAskCoreError.malformedWireResponse }
            try items.array.forEach { try content.collectItem($0) }
        }
    }
}
