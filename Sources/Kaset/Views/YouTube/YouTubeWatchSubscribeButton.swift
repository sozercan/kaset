import SwiftUI

struct YouTubeWatchSubscribeButton: View {
    let isSubscribed: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: self.toggle) {
            Text(
                self.isSubscribed
                    ? String(localized: "Subscribed")
                    : String(localized: "Subscribe")
            )
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(self.isSubscribed ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .padding(.horizontal, 16)
            .frame(height: 36)
            .compatGlass(
                interactive: true,
                tint: self.isSubscribed ? nil : PackageResourceLookup.brandAccent,
                in: Capsule()
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.subscribeButton)
    }
}
