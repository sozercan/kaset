import SwiftUI

struct MusicPlayerBarCustomizationMenu: View {
    @Bindable var settings: SettingsManager

    var body: some View {
        PlayerBarCustomizationMenu(
            hiddenControls: self.$settings.hiddenPlayerBarControls,
            controls: PlayerBarControl.allCases.filter { $0 != .playbackDetails || self.settings.nativeAudioEnabled }
        )
    }
}

struct PlayerBarCustomizationMenu<Control: PlayerBarCustomizableControl>: View {
    @Binding var hiddenControls: Set<Control>
    var controls = Array(Control.allCases)
    var onHide: ((Control) -> Void)?

    var body: some View {
        Section(String(localized: "Show in Player Bar")) {
            ForEach(self.controls) { control in
                Toggle(control.displayName, isOn: Binding(
                    get: { !self.hiddenControls.contains(control) },
                    set: { visible in
                        if !visible {
                            self.onHide?(control)
                        }
                        withAnimation(AppAnimation.standard) {
                            if visible {
                                self.hiddenControls.remove(control)
                            } else {
                                self.hiddenControls.insert(control)
                            }
                        }
                    }
                ))
            }
        }

        Divider()

        Button(String(localized: "Show All Controls")) {
            withAnimation(AppAnimation.standard) {
                self.hiddenControls.subtract(self.controls)
            }
        }
        .disabled(self.hiddenControls.isDisjoint(with: self.controls))
    }
}
