@MainActor
final class AccountPlaybackEvents {
    enum Continuity {
        case continues, interrupted
    }

    var onBrowserIdentityChange: (@MainActor (_ change: BrowserIdentityChange, Continuity) -> Void)?
    var onOwnerIdentified: (@MainActor (String?) -> Void)?
    var onLoginEnded: (@MainActor () -> Void)?
    private var playingAs: Principal?
    private var identity = BrowserIdentity.unconfirmed

    func ownerIdentified(_ ownerID: String?, isNewUser: Bool) {
        if isNewUser {
            self.onLoginEnded?()
        }
        self.onOwnerIdentified?(ownerID)
    }

    func browserIdentityChanged(to identity: BrowserIdentity, for principal: Principal, changesChannel: Bool) {
        let interrupts = changesChannel || self.playingAs.map(principal.continues) == false
        if identity != .unconfirmed || interrupts {
            self.playingAs = principal
        }
        let change = BrowserIdentityChange(from: self.identity, to: identity)
        self.identity = identity
        self.onBrowserIdentityChange?(change, interrupts ? .interrupted : .continues)
    }
}
