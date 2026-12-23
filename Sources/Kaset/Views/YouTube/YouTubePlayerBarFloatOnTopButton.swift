import SwiftUI

struct YouTubePlayerBarFloatOnTopButton: View {
    @State private var settings = SettingsManager.shared

    var body: some View {
        let help = String(localized: "Keep the video above standard windows on this Space.")
        let isOn = self.settings.keepYouTubeVideoOnTop

        PlayerBarIconButton(
            action: {
                HapticService.toggle()
                self.settings.keepYouTubeVideoOnTop.toggle()
            },
            isSelected: isOn,
            accessibilityID: AccessibilityID.YouTubeContent.videoWindowFloatOnTop,
            accessibilityLabel: String(localized: "Float on Top"),
            accessibilityValue: isOn ? String(localized: "On") : String(localized: "Off"),
            icon: {
                Image(systemName: isOn ? "pin.fill" : "pin")
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 14, height: 16)
                    .foregroundStyle(isOn ? .artworkAccent : .artwork(.primary, else: .primary))
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .accessibilityHint(Text(help))
        .help(help)
    }
}
