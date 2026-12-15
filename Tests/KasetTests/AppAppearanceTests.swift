import AppKit
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct AppAppearanceTests {
    private let expectedNames: [AppAppearance: NSAppearance.Name] = [.light: .aqua, .dark: .darkAqua]

    @Test("Saved appearance loads, falling back to system")
    func restoresSavedChoice() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }

        #expect(isolated.make().appearance == .system)
        for appearance in AppAppearance.allCases {
            isolated.set(appearance.rawValue, .appearance)
            #expect(isolated.make().appearance == appearance)
        }
        isolated.set("unknown", .appearance)
        #expect(isolated.make().appearance == .system)
    }

    @Test("Changing appearance persists it and applies it app-wide; launch reapplies it")
    func changingAppearancePersistsAndApplies() throws {
        let isolated = try IsolatedSettings()
        let application = NSApplication.shared
        let originalAppearance = application.appearance
        let originalSetting = SettingsManager.shared.appearance
        defer {
            SettingsManager.shared.appearance = originalSetting
            application.appearance = originalAppearance
            isolated.tearDown()
        }
        let manager = isolated.make()

        for appearance in [AppAppearance.dark, .light, .system] {
            manager.appearance = appearance
            #expect(isolated.stored(.appearance) as? String == appearance.rawValue)
            #expect(application.appearance?.name == self.expectedNames[appearance])
        }

        SettingsManager.shared.appearance = .dark
        application.appearance = nil
        AppDelegate().applicationWillFinishLaunching(Notification(name: NSApplication.willFinishLaunchingNotification))
        #expect(application.appearance?.name == .darkAqua)
    }
}
