import SwiftUI

struct SettingsView: View {
    @Environment(UpdaterService.self) private var updaterService
    @State private var settings = SettingsManager.shared

    var body: some View {
        TabView {
            self.tab("General", "gearshape") { GeneralSettingsView(updaterService: self.updaterService) }
            if self.settings.appExperience.includesMusic {
                self.tab("Music", "music.note") { MusicSettingsView() }
            }
            if self.settings.appExperience.includesVideo {
                self.tab("YouTube", "play.rectangle.fill") { YouTubeSettingsView() }
            }
            if self.settings.appExperience.includesMusic {
                self.tab("Equalizer", "slider.vertical.3") { EqualizerSettingsView() }
                self.tab("Scrobbling", "music.note.list") { ScrobblingSettingsView() }
                if !self.settings.useLegacyMacOS15UI, #available(macOS 26.0, *) {
                    self.tab("Intelligence", "sparkles") { IntelligenceSettingsView() }
                }
            }
            self.tab("Extensions", "puzzlepiece.extension") { ExtensionsSettingsView() }
        }
        .frame(width: 520, height: 520)
    }

    private func tab(_ title: String.LocalizationValue, _ icon: String, @ViewBuilder content: () -> some View) -> some View {
        content().tabItem { Label(String(localized: title), systemImage: icon) }
    }
}
