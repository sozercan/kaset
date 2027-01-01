import AVKit
import Observation

@MainActor
@Observable
final class NativeAirPlay {
    enum VolumeChange: Equatable {
        case set(Float)
        case toggleMute
    }

    private struct ReceiverVolume: Equatable {
        let devices: Set<NSObject>
        let level: Float
        let lastAudibleLevel: Float?
    }

    private enum StartupMute {
        case requested
        case activating(AVPlayer, until: ContinuousClock.Instant)
    }

    private static let startupResetLevel: Float = 0.1
    private(set) var isConnected = false
    private(set) var receiverName: String?
    private var receiverVolume: ReceiverVolume?
    @ObservationIgnored private var startupMute: StartupMute?
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var hasRoute: (NSObject) -> Bool = OutputContext.hasRoute
    @ObservationIgnored var contextForPlayer: (AVPlayer) -> NSObject? = OutputContext.of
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
        guard let context = self.contextForPlayer(source) else { return false }
        self.source = source
        picker.alphaValue = 0
        picker.autoresizingMask = [.width, .height]
        picker.setAccessibilityElement(false)
        self.picker = picker
        self.context = context
        self.observers = (OutputContext.changes + [OutputContext.volumeChange]).map { name in
            let changes = NotificationCenter.default.notifications(named: name)
            return Task { [weak self] in
                for await _ in changes {
                    if name == OutputContext.volumeChange {
                        self?.refreshReceiverVolume()
                    } else {
                        self?.refresh()
                    }
                }
            }
        }
        self.refresh()
        self.onChange?()
        return true
    }

    func route(_ player: AVPlayer?) {
        player?.allowsExternalPlayback = false
        guard let context, let player, self.contextForPlayer(player) != context else { return }
        OutputContext.set(context, on: player)
    }

    var volume: Double? {
        self.receiverVolume.map { Double($0.level) }
    }

    func isRouting(_ player: AVPlayer) -> Bool {
        guard let context else { return false }
        return self.contextForPlayer(player) === context
    }

    func adjustVolume(_ change: VolumeChange, preserveMuteOnStartup: Bool) -> Bool {
        if case .activating = self.startupMute, change != .set(0) {
            self.cancelStartupMute()
        }
        self.refreshReceiverVolume()
        guard let context, let receiverVolume else { return false }
        let target: Float? = switch change {
        case let .set(level): level < Float.ulpOfOne ? 0 : level
        case .toggleMute: receiverVolume.level > 0 ? 0 : receiverVolume.lastAudibleLevel
        }
        if target != 0 {
            self.cancelStartupMute()
        } else if preserveMuteOnStartup, receiverVolume.level > 0 {
            self.startupMute = .requested
        }
        if let target, target != receiverVolume.level {
            OutputContext.setVolume(target, on: context)
            self.refreshReceiverVolume()
        }
        return true
    }

    func beginItemActivation(on engine: AVPlayer) {
        if case .requested = self.startupMute, self.isRouting(engine) {
            self.startupMute = .activating(engine, until: .now + .seconds(2))
        } else {
            self.cancelStartupMute()
        }
    }

    func cancelStartupMute() {
        self.startupMute = nil
    }

    private func refreshReceiverVolume() {
        guard self.isConnected, let context, var level = OutputContext.volume(of: context) else {
            self.receiverVolume = nil
            self.cancelStartupMute()
            return
        }
        let devices = Set(OutputContext.routeDevices(context))
        guard !devices.isEmpty else {
            self.receiverVolume = nil
            self.cancelStartupMute()
            return
        }
        let sameDevices = self.receiverVolume?.devices == devices
        let startupMute = self.startupMute
        if level > 0 || !sameDevices {
            self.cancelStartupMute()
        }
        if level == Self.startupResetLevel, sameDevices, self.receiverVolume?.level == 0,
           case let .activating(engine, deadline) = startupMute, ContinuousClock.now < deadline,
           engine.currentItem != nil, self.isRouting(engine)
        {
            OutputContext.setVolume(0, on: context)
            level = OutputContext.volume(of: context) ?? level
        }
        let previousLevel = sameDevices ? self.receiverVolume?.lastAudibleLevel : nil
        self.receiverVolume = ReceiverVolume(devices: devices, level: level, lastAudibleLevel: level > 0 ? level : previousLevel)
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
        let changed = connected != self.isConnected
        self.isConnected = connected
        self.receiverName = connected ? self.context.flatMap(OutputContext.receiverName) : nil
        self.refreshReceiverVolume()
        if changed {
            self.onChange?()
        }
    }
}

enum OutputContext {
    static let changes = [
        "AVOutputContextOutputDeviceDidChangeNotification",
        "AVOutputContextOutputDevicesDidChangeNotification",
    ].map { Notification.Name($0) }

    static let volumeChange = Notification.Name("AVOutputContextVolumeDidChangeNotification")
    private static let getter = NSSelectorFromString("outputContext")
    private static let setter = NSSelectorFromString("setOutputContext:")
    private static let volumeSetter = NSSelectorFromString("setVolume:")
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
        !self.routeDevices(context).isEmpty
    }

    static func receiverName(_ context: NSObject) -> String? {
        let names = self.routeDevices(context).compactMap { device in
            let name = self.value("name", of: device) as? String ?? self.value("deviceName", of: device) as? String
            return name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        }
        return Set(names).sorted().joined(separator: ", ").nonEmpty
    }

    static func routeDevices(_ context: NSObject) -> [NSObject] {
        let group = self.value("outputDevices", of: context) as? [NSObject] ?? []
        let single = self.value("outputDevice", of: context) as? NSObject
        return (group + [single].compactMap(\.self)).filter { device in
            let features = self.value("deviceFeatures", of: device) as? Int ?? 0
            return features & self.audioAndVideo != 0
        }
    }

    static func volume(of context: NSObject) -> Float? {
        guard self.supportsVolume(context), let level = self.value("volume", of: context) as? NSNumber,
              (0 ... 1).contains(level.floatValue) else { return nil }
        return level.floatValue
    }

    static func setVolume(_ volume: Float, on context: NSObject) {
        guard self.supportsVolume(context) else { return }
        context.setValue(NSNumber(value: volume), forKey: "volume")
    }

    private static func supportsVolume(_ context: NSObject) -> Bool {
        context.responds(to: self.volumeSetter) && (self.value("canSetVolume", of: context) as? NSNumber)?.boolValue == true
    }

    private static func value(_ key: String, of object: NSObject) -> Any? {
        object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
    }
}
