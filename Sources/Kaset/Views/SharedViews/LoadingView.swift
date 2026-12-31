import SwiftUI

struct LoadingView: View {
    let message: String

    init(_ message: String = String(localized: "Loading...")) {
        self.message = message
    }

    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.regular)
                .frame(width: 20, height: 20)
            Text(self.message)
                .foregroundStyle(.artworkSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
