struct YouTubeVideoWindowFullscreenIntentState: Equatable {
    private(set) var returnsInlineOnExit = false

    mutating func requestReturnInlineOnExit() {
        self.returnsInlineOnExit = true
    }

    mutating func cancelReturnInlineOnExit() {
        self.returnsInlineOnExit = false
    }

    mutating func consumeReturnInlineOnExit() -> Bool {
        let shouldReturn = self.returnsInlineOnExit
        self.returnsInlineOnExit = false
        return shouldReturn
    }
}
