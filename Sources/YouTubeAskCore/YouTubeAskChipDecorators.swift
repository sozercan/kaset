import Foundation

enum YouTubeAskChipDecorators {
    static func containsUnsupported(_ value: YouTubeAskJSONValue, label: String) -> Bool {
        if value.isArray {
            return value.array.contains { Self.containsUnsupported($0, label: label) }
        }
        return value.object.contains { key, nested in
            let key = key.lowercased()
            if key == "onclick" {
                return !Self.isLocalUserTurnInsertion(nested, label: label)
            }
            return key == "innertubecommand" || key == "commandmetadata" || key.hasSuffix("command")
                || key.hasSuffix("endpoint") || key.contains("decorator")
                || Self.containsUnsupported(nested, label: label)
        }
    }

    private static func isLocalUserTurnInsertion(_ value: YouTubeAskJSONValue, label: String) -> Bool {
        guard let onClick = value.exactly(["clickTrackingParams", "listMutationCommand"]),
              onClick["clickTrackingParams"]?.isNonemptyString == true,
              let mutation = onClick["listMutationCommand"]?.exactly(["operations"])?["operations"]?
                  .exactly(["operations", "scrollConfig"]),
              let operations = mutation["operations"]?.array, operations.count == 1,
              let insertion = operations[0].exactly(["insertItemSectionContent"])?["insertItemSectionContent"]?
                  .exactly(["contents", "insertByPositionInSection"]),
              let contents = insertion["contents"]?.array,
              let position = insertion["insertByPositionInSection"]?.exactly(["position", "sectionTargetId"])
        else { return false }
        let userTurns = contents.filter { Self.isUserTurn($0, label: label) }
        let loadings = contents.filter(Self.isLoading)
        return contents.count == 2 && userTurns.count == 1 && loadings.count == 1
            && position["position"]?.isNonemptyString == true
            && position["sectionTargetId"]?.isNonemptyString == true
            && Self.isScrollConfig(mutation["scrollConfig"])
    }

    private static func isUserTurn(_ value: YouTubeAskJSONValue, label: String) -> Bool {
        guard let turn = value.exactly(["chatUserTurnViewModel"])?["chatUserTurnViewModel"]?
            .exactly(["backgroundStyle", "text"])
        else { return false }
        return turn["backgroundStyle"]?.isNonemptyString == true && turn["text"]?.stringValue == label
    }

    private static func isLoading(_ value: YouTubeAskJSONValue) -> Bool {
        let keys: Set = ["animation", "darkThemeAnimation", "loadingAnimationA11yLabel", "targetId"]
        guard let loading = value.exactly(["chatLoadingViewModel"])?["chatLoadingViewModel"]?.exactly(keys) else {
            return false
        }
        return loading["loadingAnimationA11yLabel"]?.isNonemptyString == true
            && loading["targetId"]?.isNonemptyString == true
            && Self.isAnimation(loading["animation"])
            && Self.isAnimation(loading["darkThemeAnimation"])
    }

    private static func isAnimation(_ value: YouTubeAskJSONValue?) -> Bool {
        guard let lottie = value?.exactly(["lottieAnimationViewModel"])?["lottieAnimationViewModel"]?
            .exactly(["loop", "trustedAnimationUrl"])
        else { return false }
        let url = lottie["trustedAnimationUrl"]?.exactly(["privateDoNotAccessOrElseTrustedResourceUrlWrappedValue"])
        switch lottie["loop"] {
        case .bool, .number:
            return url?["privateDoNotAccessOrElseTrustedResourceUrlWrappedValue"]?.isNonemptyString == true
        default:
            return false
        }
    }

    private static func isScrollConfig(_ value: YouTubeAskJSONValue?) -> Bool {
        guard let scroll = value?.exactly(["scrollToItem"])?["scrollToItem"]?.exactly(["item", "scrollPosition"]),
              let item = scroll["item"]?.exactly(["itemTargetId", "sectionTargetId"])
        else { return false }
        return scroll["scrollPosition"]?.isNonemptyString == true
            && item["itemTargetId"]?.isNonemptyString == true
            && item["sectionTargetId"]?.isNonemptyString == true
    }
}
