import Foundation

struct WhatsNewVersionStore {
    var defaults: UserDefaults = .standard

    func hasPresented(_ version: WhatsNew.Version) -> Bool {
        self.defaults.bool(forKey: Self.key(for: version))
    }

    func markPresented(_ version: WhatsNew.Version) {
        self.defaults.set(true, forKey: Self.key(for: version))
    }

    private static func key(for version: WhatsNew.Version) -> String {
        "com.kaset.whatsNew.presented.\(version)"
    }
}
