import SwiftUI

struct SidebarFooterView: View {
    @State private var settings = SettingsManager.shared

    var body: some View {
        VStack(spacing: 8) {
            SidebarProfileView()
            if self.settings.appExperience.showsSourceToggle {
                SourceToggleView()
            }
        }
        .padding(.horizontal, SidebarMetrics.gap)
        .padding(.bottom, 8)
    }
}

extension View {
    func sidebarSurface() -> some View {
        self
            .safeAreaPadding(.bottom, 12)
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                        .ignoresSafeArea(edges: [.top, .horizontal])
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 20)
                }
            }
            .compatTranslucentSidebar()
    }
}
