import SwiftUI

struct PlayerBarCustomizationMenu<Control: PlayerBarCustomizableControl>: View {
    @Binding var hiddenControls: Set<Control>
    var onHide: ((Control) -> Void)?

    var body: some View {
        Section(String(localized: "Show in Player Bar")) {
            ForEach(Control.allCases) { control in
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
                self.hiddenControls = []
            }
        }
        .disabled(self.hiddenControls.isEmpty)
    }
}
