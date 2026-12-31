import SwiftUI

struct YouTubeWatchPoppedOutPlaceholder: View {
    let dockInline: () -> Void

    var body: some View {
        Rectangle()
            .fill(.black)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                VStack(spacing: 12) {
                    Image(systemName: "pip.exit")
                        .font(.system(size: 40))
                        .foregroundStyle(.white.opacity(0.7))
                        .accessibilityHidden(true)
                    Text("This video is playing in the pop-out player.", comment: "Watch view placeholder while popped out")
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.7))
                    Button(action: self.dockInline) {
                        Text("Move Video Here", comment: "Button that docks the popped-out video back inline")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchMoveHere)
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchSurface)
    }
}
