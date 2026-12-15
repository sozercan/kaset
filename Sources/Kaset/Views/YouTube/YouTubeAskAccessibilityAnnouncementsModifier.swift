import AppKit
import SwiftUI

extension View {
    func youtubeAskAccessibilityAnnouncements(viewModel: YouTubeAskViewModel) -> some View {
        self.modifier(YouTubeAskAccessibilityAnnouncementsModifier(viewModel: viewModel))
    }
}

struct YouTubeAskAccessibilityAnnouncementsModifier: ViewModifier {
    let viewModel: YouTubeAskViewModel

    func body(content: Content) -> some View {
        content
            .onChange(of: self.viewModel.accessibilityAnnouncement) { _, announcement in
                guard let announcement else { return }
                self.postLiveRegionAnnouncement(YouTubeAskAccessibilityCopy.announcementText(for: announcement.kind))
            }
            .onChange(of: self.viewModel.presentationError) { _, error in
                guard let error else { return }
                self.postLiveRegionAnnouncement(YouTubeAskAccessibilityCopy.errorText(for: error))
            }
    }

    private func postLiveRegionAnnouncement(_ message: String) {
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ]
        )
    }
}
