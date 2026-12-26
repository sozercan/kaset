@testable import Kaset

extension Channel {
    static let primary = Channel(id: "primary", brandID: nil, scopeID: "scope-primary")

    static func brand(_ brandID: String) -> Channel {
        Channel(id: brandID, brandID: brandID, scopeID: "scope-\(brandID)")
    }
}

extension AuthService {
    func signIn(as channel: Channel = .primary, sapisid: String = "test-sapisid", identity: BrowserIdentity = .verified) {
        self.completeLogin(sapisid: sapisid)
        self.publish(.selected(channel, identity))
    }
}

extension PlayerService {
    var usesCookieFreeDataStore: Bool {
        self.authService?.playbackDataStore == .cookieFree
    }
}
