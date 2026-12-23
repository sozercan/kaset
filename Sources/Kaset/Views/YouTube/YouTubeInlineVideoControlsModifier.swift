import AppKit
import SwiftUI

struct YouTubeInlineVideoControlsModifier: ViewModifier {
    @MainActor
    private final class UserActivity {
        var lastActivity = ContinuousClock.now
        var lastPointerLocation: CGPoint?
        var isPointerInside = false
    }

    private static let tabKeyCode: UInt16 = 48

    let isEnabled: Bool

    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

    @State private var activity = UserActivity()
    @State private var isRecentlyActive = false
    @State private var isPointerOverControls = false
    @State private var isVolumeOverlayPresented = false
    @State private var isMenuOpen = false
    @State private var isKeyboardNavigating = false

    func body(content: Content) -> some View {
        content
            .background {
                if self.isEnabled {
                    YouTubeKeyActivityMonitor { event in
                        self.handleKeyDown(event)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                self.controlsOverlay
            }
            .onContinuousHover(perform: self.handleHover)
            .task(id: self.isEnabled && self.isRecentlyActive) {
                await self.hideWhenIdle()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
                self.isMenuOpen = self.isPointerOverControls
            }
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
                self.isMenuOpen = false
            }
            .onChange(of: self.isMenuOpen) { _, isOpen in
                self.registerActivityAfterPopupCloses(isOpen)
            }
            .onChange(of: self.isVolumeOverlayPresented) { _, isPresented in
                self.registerActivityAfterPopupCloses(isPresented)
            }
            .onChange(of: self.showsControls) { _, shows in
                if !shows, self.isEnabled, self.activity.isPointerInside, NSApp.isActive {
                    NSCursor.setHiddenUntilMouseMoves(true)
                }
            }
            .onChange(of: self.isEnabled) { _, isEnabled in
                if !isEnabled {
                    self.resetInteractionState()
                }
            }
    }

    private var controlsOverlay: some View {
        ZStack {
            if self.isEnabled, self.showsControls {
                YouTubePlayerBar(
                    isDetachedWindow: false,
                    onVolumeOverlayChange: { isPresented in
                        self.isVolumeOverlayPresented = isPresented
                    }
                )
                .environment(\.usesProgressiveBlur, false)
                .onHover { hovering in
                    self.isPointerOverControls = hovering
                }
                .onDisappear {
                    self.isPointerOverControls = false
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: self.showsControls)
    }

    private var showsControls: Bool {
        YouTubeInlineControlsVisibility.shouldShow(
            isPlaying: self.youtubePlayer.isPlaying,
            isRecentlyActive: self.isRecentlyActive,
            isPointerOverControls: self.isPointerOverControls,
            isControlPopupOpen: self.isVolumeOverlayPresented || self.isMenuOpen,
            isAssistiveNavigationActive: self.isVoiceOverEnabled || self.isKeyboardNavigating
        )
    }

    private func handleHover(_ phase: HoverPhase) {
        guard self.isEnabled else { return }
        switch phase {
        case let .active(location):
            self.activity.isPointerInside = true
            guard location != self.activity.lastPointerLocation else { return }
            self.activity.lastPointerLocation = location
            self.isKeyboardNavigating = false
            self.registerActivity()
        case .ended:
            self.activity.isPointerInside = false
            self.activity.lastPointerLocation = nil
            self.isRecentlyActive = false
        }
    }

    private func handleKeyDown(_ event: NSEvent) {
        if event.keyCode == Self.tabKeyCode, NSApp.isFullKeyboardAccessEnabled {
            self.isKeyboardNavigating = true
        }
        self.registerActivity()
    }

    private func registerActivityAfterPopupCloses(_ isOpen: Bool) {
        if !isOpen, self.activity.isPointerInside {
            self.registerActivity()
        }
    }

    private func resetInteractionState() {
        self.activity.isPointerInside = false
        self.activity.lastPointerLocation = nil
        self.isRecentlyActive = false
        self.isPointerOverControls = false
        self.isVolumeOverlayPresented = false
        self.isMenuOpen = false
        self.isKeyboardNavigating = false
    }

    private func registerActivity() {
        self.activity.lastActivity = .now
        if !self.isRecentlyActive {
            self.isRecentlyActive = true
        }
    }

    private func hideWhenIdle() async {
        guard self.isEnabled, self.isRecentlyActive else { return }
        while true {
            let deadline = self.activity.lastActivity + YouTubeInlineControlsVisibility.idleDelay
            guard await (try? Task.sleep(until: deadline, clock: .continuous)) != nil else { return }
            if ContinuousClock.now >= self.activity.lastActivity + YouTubeInlineControlsVisibility.idleDelay {
                break
            }
        }
        self.isRecentlyActive = false
    }
}
