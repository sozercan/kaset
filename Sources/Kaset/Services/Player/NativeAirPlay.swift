import AVKit
import Observation

@MainActor
@Observable
final class NativeAirPlay {
    private(set) var isConnected = false
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var hasRoute: (NSObject) -> Bool = OutputContext.hasRoute
    @ObservationIgnored private var source: AVPlayer?
    @ObservationIgnored private var picker: AVRoutePickerView?
    @ObservationIgnored private var context: NSObject?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    @ObservationIgnored private var disconnecting: Task<Void, Never>?
    @ObservationIgnored var disconnectGrace: Duration = .seconds(5)
    @ObservationIgnored var keepsWebOutput = false
    @ObservationIgnored var resumesOnWebRoute = false
    @ObservationIgnored private weak var anchor: NSView?

    isolated deinit {
        self.disconnecting?.cancel()
        self.observers.forEach { $0.cancel() }
    }

    var screenPoint: CGPoint? {
        self.anchor?.screenCenter
    }

    func showPicker(in view: NSView) -> Bool {
        guard self.prepareContext(), let picker,
              let button = picker.subviews.lazy.compactMap({ $0 as? NSButton }).first else { return false }
        self.anchor = view
        self.keepsWebOutput = false
        picker.frame = view.bounds
        view.addSubview(picker)
        button.performClick(nil)
        return true
    }

    @discardableResult
    func prepareContext() -> Bool {
        guard self.context == nil else { return true }
        let source = AVPlayer()
        let picker = AVRoutePickerView()
        picker.player = source
        guard let context = OutputContext.of(source) else { return false }
        self.source = source
        picker.alphaValue = 0
        picker.autoresizingMask = [.width, .height]
        picker.setAccessibilityElement(false)
        self.picker = picker
        self.context = context
        self.observers = OutputContext.changes.map { name in
            let changes = NotificationCenter.default.notifications(named: name)
            return Task { [weak self] in
                for await _ in changes {
                    self?.refresh()
                }
            }
        }
        self.refresh()
        self.onChange?()
        return true
    }

    func route(_ player: AVPlayer?) {
        player?.allowsExternalPlayback = false
        guard let context, let player, OutputContext.of(player) != context else { return }
        OutputContext.set(context, on: player)
    }

    func webRouteEnded(isConfirmed: @escaping @MainActor () -> Bool) {
        self.disconnecting?.cancel()
        self.disconnecting = Task { [weak self, disconnectGrace] in
            repeat {
                try? await Task.sleep(for: disconnectGrace)
                guard !Task.isCancelled else { return }
            } while !isConfirmed()
            self?.disconnecting = nil
            self?.forget()
        }
    }

    var isConfirmingDisconnect: Bool {
        self.disconnecting != nil
    }

    func keepRoute() {
        self.disconnecting?.cancel()
        self.disconnecting = nil
    }

    private func forget() {
        self.observers.forEach { $0.cancel() }
        self.observers.removeAll()
        self.picker?.removeFromSuperview()
        self.picker = nil
        self.source = nil
        self.context = nil
        self.refresh()
    }

    func refresh() {
        let connected = self.context.map(self.hasRoute) ?? false
        guard connected != self.isConnected else { return }
        self.isConnected = connected
        self.onChange?()
    }
}

enum OutputContext {
    static let changes = [
        "AVOutputContextOutputDeviceDidChangeNotification",
        "AVOutputContextOutputDevicesDidChangeNotification",
    ].map { Notification.Name($0) }

    private static let getter = NSSelectorFromString("outputContext")
    private static let setter = NSSelectorFromString("setOutputContext:")
    private static let audioAndVideo = 1 | 4

    static func of(_ player: AVPlayer) -> NSObject? {
        guard player.responds(to: self.getter), player.responds(to: self.setter) else { return nil }
        return player.perform(self.getter)?.takeUnretainedValue() as? NSObject
    }

    static func set(_ context: NSObject, on player: AVPlayer) {
        guard player.responds(to: self.setter) else { return }
        player.perform(self.setter, with: context)
    }

    static func hasRoute(_ context: NSObject) -> Bool {
        let group = self.value("outputDevices", of: context) as? [NSObject] ?? []
        let single = self.value("outputDevice", of: context) as? NSObject
        return (group + [single].compactMap(\.self)).contains { device in
            let features = self.value("deviceFeatures", of: device) as? Int ?? 0
            return features & self.audioAndVideo != 0
        }
    }

    private static func value(_ key: String, of object: NSObject) -> Any? {
        object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
    }
}
