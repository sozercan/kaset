import SwiftUI

struct LiveBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(.white)
                .frame(width: 6, height: 6)
            Text("LIVE", comment: "Live badge on artist episode card")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .tracking(0.5)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.red, in: .capsule)
    }
}
