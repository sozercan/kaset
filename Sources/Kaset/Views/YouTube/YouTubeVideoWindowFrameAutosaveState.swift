struct YouTubeVideoWindowFrameAutosaveState: Equatable {
    enum Transition {
        case willEnterFullScreen
        case didFailToEnterFullScreen
        case didExitFullScreen
    }

    let restorableName: String
    private(set) var currentName: String

    init(restorableName: String, currentName: String? = nil) {
        self.restorableName = restorableName
        self.currentName = currentName ?? restorableName
    }

    mutating func handle(_ transition: Transition) {
        switch transition {
        case .willEnterFullScreen:
            self.currentName = ""
        case .didFailToEnterFullScreen, .didExitFullScreen:
            self.currentName = self.restorableName
        }
    }
}
