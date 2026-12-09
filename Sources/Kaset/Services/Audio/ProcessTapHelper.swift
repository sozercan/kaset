import ApplicationServices
import CoreAudio
import CoreGraphics
import Darwin
import Foundation

final class ProcessTapHelper {
    struct AudioProcessCandidate: Equatable {
        let objectID: AudioObjectID
        let pid: pid_t
        let parentPID: pid_t
        let processName: String?
        let launcherName: String?
    }

    enum StartFailure: Error {
        case noAudioSource
        case tapCreation(OSStatus)
        case permissionDenied
        case aggregateDeviceCreation
    }

    private static let tapName = "com.sertacozercan.Kaset.EQ.Tap"
    private static let aggregateName = "Kaset EQ Aggregate"
    private static let aggregateUIDPrefix = "com.sertacozercan.Kaset.EQ.Aggregate."
    private static let webKitAudioBundleIDs: Set = ["com.apple.WebKit.WebContent", "com.apple.WebKit.GPU"]
    private static let logger = DiagnosticsLogger.equalizer
    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let hostProcessNames: [String] = {
        let names = [
            ProcessInfo.processInfo.processName,
            Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
            Bundle.main.object(forInfoDictionaryKey: kCFBundleNameKey as String) as? String,
        ]
        return Array(Set(names.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
    }()

    private(set) var aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
    private var tapID = AudioObjectID(kAudioObjectUnknown)

    deinit {
        self.stop()
    }

    func start() -> Result<Void, StartFailure> {
        guard self.tapID == kAudioObjectUnknown else { return .success(()) }
        guard CGPreflightScreenCaptureAccess() else {
            Self.logger.warning("screen / system-audio recording permission missing — not creating tap")
            return .failure(.permissionDenied)
        }
        Self.destroyOrphanedAggregates()
        let processObjects = Self.audioObjectsToTap()
        guard !processObjects.isEmpty else {
            Self.logger.info("no WebKit audio process registered yet — waiting for playback")
            return .failure(.noAudioSource)
        }
        Self.logger.info("tapping \(processObjects.count) WebKit process object(s)")
        let description = CATapDescription(stereoMixdownOfProcesses: processObjects)
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        description.isExclusive = false
        description.name = Self.tapName
        var newTapID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &newTapID)
        guard status == noErr else {
            Self.logger.error("AudioHardwareCreateProcessTap failed: \(status)")
            if newTapID != kAudioObjectUnknown {
                AudioHardwareDestroyProcessTap(newTapID)
            }
            return .failure(.tapCreation(status))
        }
        self.tapID = newTapID
        guard let aggregate = Self.makeAggregateDevice(wrapping: newTapID) else {
            self.stop()
            return .failure(.aggregateDeviceCreation)
        }
        self.aggregateDeviceID = aggregate
        return .success(())
    }

    func stop() {
        if self.aggregateDeviceID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(self.aggregateDeviceID)
            self.aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
        }
        if self.tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(self.tapID)
            self.tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    static func selectOwnedAudioObjects(
        from candidates: [AudioProcessCandidate],
        ourPID: pid_t,
        ownedChildPIDs: Set<pid_t>,
        hostProcessNames: [String]
    ) -> [AudioObjectID] {
        let ownsName = { (name: String?) in
            hostProcessNames.contains { name?.range(of: $0, options: [.caseInsensitive, .anchored]) != nil }
        }
        return candidates.filter { candidate in
            candidate.pid > 0 && (
                candidate.parentPID == ourPID || ownedChildPIDs.contains(candidate.pid)
                    || ownsName(candidate.processName) || ownsName(candidate.launcherName)
            )
        }.map(\.objectID)
    }

    private static func audioObjectsToTap() -> [AudioObjectID] {
        let ourPID = ProcessInfo.processInfo.processIdentifier
        let candidates = self.objects(kAudioHardwarePropertyProcessObjectList).compactMap { objectID -> AudioProcessCandidate? in
            guard let bundleID = self.string(objectID, kAudioProcessPropertyBundleID), self.webKitAudioBundleIDs.contains(bundleID) else {
                return nil
            }
            let pid = self.read(objectID, kAudioProcessPropertyPID, pid_t(-1)) ?? -1
            return AudioProcessCandidate(
                objectID: objectID,
                pid: pid,
                parentPID: pid > 0 ? self.parentPID(of: pid) : -1,
                processName: pid > 0 ? self.processName(of: pid) : nil,
                launcherName: pid > 0 ? self.launcherProcessName(of: pid) : nil
            )
        }
        let ours = self.selectOwnedAudioObjects(
            from: candidates,
            ourPID: ourPID,
            ownedChildPIDs: self.childPIDs(of: ourPID),
            hostProcessNames: self.hostProcessNames
        )
        if ours.isEmpty, !candidates.isEmpty {
            self.logger.warning(
                "found \(candidates.count) WebKit audio process(es) but none were provably owned by Kaset; skipping tap to avoid hijacking unrelated audio"
            )
        }
        return ours
    }

    private static func makeAggregateDevice(wrapping tapID: AudioObjectID) -> AudioObjectID? {
        guard let outputDevice = self.read(self.system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(kAudioObjectUnknown)),
              outputDevice != kAudioObjectUnknown,
              let outputUID = self.string(outputDevice, kAudioDevicePropertyDeviceUID)
        else {
            self.logger.error("could not resolve default output device UID")
            return nil
        }
        let subDevice: [String: NSObject] = [kAudioSubDeviceUIDKey: outputUID as NSString]
        let subTap: [String: NSObject] = [
            kAudioSubTapUIDKey: (self.string(tapID, kAudioTapPropertyUID) ?? "") as NSString,
            kAudioSubTapDriftCompensationKey: NSNumber(value: true),
        ]
        let description: [String: NSObject] = [
            kAudioAggregateDeviceUIDKey: (self.aggregateUIDPrefix + UUID().uuidString) as NSString,
            kAudioAggregateDeviceNameKey: self.aggregateName as NSString,
            kAudioAggregateDeviceIsPrivateKey: NSNumber(value: true),
            kAudioAggregateDeviceIsStackedKey: NSNumber(value: false),
            kAudioAggregateDeviceMainSubDeviceKey: outputUID as NSString,
            kAudioAggregateDeviceTapAutoStartKey: NSNumber(value: true),
            kAudioAggregateDeviceSubDeviceListKey: [subDevice] as NSArray,
            kAudioAggregateDeviceTapListKey: [subTap] as NSArray,
        ]
        var aggregateID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &aggregateID)
        guard status == noErr else {
            self.logger.error("AudioHardwareCreateAggregateDevice failed: \(status)")
            return nil
        }
        return aggregateID
    }

    private static func destroyOrphanedAggregates() {
        for deviceID in self.objects(kAudioHardwarePropertyDevices) {
            guard let uid = self.string(deviceID, kAudioDevicePropertyDeviceUID), uid.hasPrefix(self.aggregateUIDPrefix) else { continue }
            let status = AudioHardwareDestroyAggregateDevice(deviceID)
            if status == noErr {
                self.logger.info("destroyed orphaned aggregate \(uid)")
            } else {
                self.logger.warning("failed to destroy orphaned aggregate \(uid): \(status)")
            }
        }
    }

    static func read<Value>(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: Value) -> Value? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, $0) }
        return status == noErr ? value : nil
    }

    private static func string(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        let value = self.read(objectID, selector, Unmanaged<CFString>?.none)
        return value?.map { $0.takeRetainedValue() as String }
    }

    private static func objects(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self.system, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard !objects.isEmpty else { return [] }
        let status = objects.withUnsafeMutableBytes { buffer in
            buffer.baseAddress.map { AudioObjectGetPropertyData(self.system, &address, 0, nil, &size, $0) } ?? -1
        }
        return status == noErr ? objects : []
    }

    private static func parentPID(of pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? pid_t(info.pbi_ppid) : -1
    }

    private static func childPIDs(of parentPID: pid_t) -> Set<pid_t> {
        var capacity = 8
        while true {
            var children = [pid_t](repeating: 0, count: capacity)
            let bytes = children.withUnsafeMutableBytes { buffer in
                proc_listchildpids(parentPID, buffer.baseAddress, Int32(buffer.count))
            }
            guard bytes >= 0 else { return [] }
            let count = Int(bytes) / MemoryLayout<pid_t>.size
            if count < capacity {
                return Set(children.prefix(count).filter { $0 > 0 })
            }
            capacity *= 2
        }
    }

    private static func processName(of pid: pid_t) -> String? {
        var psn = ProcessSerialNumber()
        guard self.legacyGetProcessForPID(pid, &psn) == noErr else { return nil }
        return self.copyProcessName(for: psn)
    }

    private static func launcherProcessName(of pid: pid_t) -> String? {
        var psn = ProcessSerialNumber()
        guard self.legacyGetProcessForPID(pid, &psn) == noErr else { return nil }
        var info = ProcessInfoRec()
        info.processInfoLength = UInt32(MemoryLayout<ProcessInfoRec>.size)
        guard self.legacyGetProcessInformation(&psn, &info) == noErr,
              info.processLauncher.highLongOfPSN != 0 || info.processLauncher.lowLongOfPSN != 0
        else { return nil }
        return self.copyProcessName(for: info.processLauncher)
    }

    private static func copyProcessName(for psn: ProcessSerialNumber) -> String? {
        var psn = psn
        var name: Unmanaged<CFString>?
        guard self.legacyCopyProcessName(&psn, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    @_silgen_name("GetProcessForPID")
    private static func legacyGetProcessForPID(_ pid: pid_t, _ psn: UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

    @_silgen_name("GetProcessInformation")
    private static func legacyGetProcessInformation(
        _ psn: UnsafeMutablePointer<ProcessSerialNumber>,
        _ info: UnsafeMutablePointer<ProcessInfoRec>
    ) -> OSErr

    @_silgen_name("CopyProcessName")
    private static func legacyCopyProcessName(
        _ psn: UnsafeMutablePointer<ProcessSerialNumber>,
        _ name: UnsafeMutablePointer<Unmanaged<CFString>?>
    ) -> OSStatus
}
