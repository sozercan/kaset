import AppKit

@MainActor
final class PlaybackSpaceKeyMonitor {
    private var monitor: Any?

    static func shouldPlayPause(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, isRepeat: Bool, in window: NSWindow?) -> Bool {
        let modifiers = modifiers.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad])
        guard keyCode == 49, !isRepeat, modifiers.isEmpty, let window else { return false }
        return MainWindowLayout.isPrimaryWindow(window) && window.firstResponder is NSTableView
    }

    func start(isPlaybackCommandEnabled: @escaping @MainActor () -> Bool, onPlayPause: @escaping @MainActor () -> Void) {
        guard self.monitor == nil else { return }
        self.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let (keyCode, modifiers, isRepeat) = (event.keyCode, event.modifierFlags, event.isARepeat)
            let window = event.window ?? NSApp.keyWindow
            let handled = MainActor.assumeIsolated {
                guard Self.shouldPlayPause(keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat, in: window),
                      isPlaybackCommandEnabled()
                else { return false }
                onPlayPause()
                return true
            }
            return handled ? nil : event
        }
    }

    isolated deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
