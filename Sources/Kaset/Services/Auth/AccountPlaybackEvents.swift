@MainActor
final class AccountPlaybackEvents {
    enum Continuity {
        case continues, interrupted
    }

    var onBrowserIdentityChange: (@MainActor (BrowserIdentity, Continuity) -> Void)?
    var onOwnerIdentified: (@MainActor (String?) -> Void)?
    var onLoginEnded: (@MainActor () -> Void)?
    private var playingAs: Principal?

    func browserIdentityChanged(to identity: BrowserIdentity, for principal: Principal, changesChannel: Bool) {
        let interrupts = changesChannel || self.playingAs.map(principal.continues) == false
        if identity != .unconfirmed || interrupts {
            self.playingAs = principal
        }
        self.onBrowserIdentityChange?(identity, interrupts ? .interrupted : .continues)
    }
}
