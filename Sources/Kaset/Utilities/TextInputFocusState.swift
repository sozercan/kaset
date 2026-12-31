import AppKit
import SwiftUI

@MainActor
@Observable
final class TextInputFocusState {
    private(set) var isFocused = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    func startMonitoring() {
        guard self.observers.isEmpty else { return }
        let names = [
            NSControl.textDidBeginEditingNotification,
            NSControl.textDidEndEditingNotification,
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification,
        ]
        self.observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.update() }
            }
        }
        self.update()
    }

    isolated deinit {
        self.observers.forEach(NotificationCenter.default.removeObserver)
    }

    private func update() {
        let responder = NSApplication.shared.keyWindow?.firstResponder
        self.isFocused = responder is NSTextView || responder is NSTextField
    }
}
