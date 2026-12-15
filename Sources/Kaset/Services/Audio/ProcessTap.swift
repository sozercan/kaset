import ApplicationServices
import CoreAudio
import CoreGraphics
import Darwin
import Foundation

struct ProcessTap {
    struct Candidate: Equatable {
        let objectID: AudioObjectID
        let pid: pid_t
        let parentPID: pid_t
        let names: [String]
    }

    private static let aggregateUIDPrefix = "com.sertacozercan.Kaset.EQ.Aggregate."
    private static let webKitAudioBundleIDs: Set = ["com.apple.WebKit.WebContent", "com.apple.WebKit.GPU"]
    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let logger = DiagnosticsLogger.equalizer
    private static let hostNames = Set([
        ProcessInfo.processInfo.processName,
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
        Bundle.main.object(forInfoDictionaryKey: kCFBundleNameKey as String) as? String,
    ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })

    let tapID: AudioObjectID
    let aggregateID: AudioObjectID

    static func create() throws(EqualizerAudioEngine.StartFailure) -> ProcessTap {
        guard CGPreflightScreenCaptureAccess() else { throw .permissionDenied }
        self.destroyOrphanedAggregates()
        let objects = self.ownedWebKitAudioObjects()
        guard !objects.isEmpty else { throw .noAudioSource }
        let description = CATapDescription(stereoMixdownOfProcesses: objects)
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        description.isExclusive = false
        description.name = "com.sertacozercan.Kaset.EQ.Tap"
        var tapID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else {
            self.logger.error("AudioHardwareCreateProcessTap failed: \(status)")
            if tapID != kAudioObjectUnknown {
                AudioHardwareDestroyProcessTap(tapID)
            }
            throw .tapCreation(status)
        }
        guard let aggregateID = self.makeAggregateDevice(wrapping: tapID) else {
            AudioHardwareDestroyProcessTap(tapID)
            throw .aggregateDeviceCreation
        }
        return ProcessTap(tapID: tapID, aggregateID: aggregateID)
    }

    func destroy() {
        AudioHardwareDestroyAggregateDevice(self.aggregateID)
        AudioHardwareDestroyProcessTap(self.tapID)
    }

    static func owned(_ candidates: [Candidate], ourPID: pid_t, childPIDs: Set<pid_t>, hostNames: Set<String>) -> [AudioObjectID] {
        candidates.filter { candidate in
            candidate.pid > 0 && (candidate.parentPID == ourPID || childPIDs.contains(candidate.pid) || candidate.names.contains { name in
                hostNames.contains { name.range(of: $0, options: [.caseInsensitive, .anchored]) != nil }
            })
        }.map(\.objectID)
    }

    private static func ownedWebKitAudioObjects() -> [AudioObjectID] {
        let ourPID = ProcessInfo.processInfo.processIdentifier
        let candidates = self.objects(kAudioHardwarePropertyProcessObjectList).compactMap { objectID -> Candidate? in
            guard let bundleID = self.string(objectID, kAudioProcessPropertyBundleID), self.webKitAudioBundleIDs.contains(bundleID),
                  let pid = self.read(objectID, kAudioProcessPropertyPID, pid_t(-1)), pid > 0
            else { return nil }
            return Candidate(objectID: objectID, pid: pid, parentPID: self.parentPID(of: pid), names: self.processNames(of: pid))
        }
        let owned = self.owned(candidates, ourPID: ourPID, childPIDs: self.childPIDs(of: ourPID), hostNames: self.hostNames)
        if owned.isEmpty, !candidates.isEmpty {
            self.logger.warning("Skipping \(candidates.count) WebKit audio process(es) not owned by Kaset")
        }
        return owned
    }

    private static func makeAggregateDevice(wrapping tapID: AudioObjectID) -> AudioObjectID? {
        guard let output = self.read(self.system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(kAudioObjectUnknown)),
              let outputUID = self.string(output, kAudioDevicePropertyDeviceUID),
              let tapUID = self.string(tapID, kAudioTapPropertyUID)
        else { return nil }
        let description: [String: NSObject] = [
            kAudioAggregateDeviceUIDKey: (self.aggregateUIDPrefix + UUID().uuidString) as NSString,
            kAudioAggregateDeviceNameKey: "Kaset EQ Aggregate" as NSString,
            kAudioAggregateDeviceIsPrivateKey: NSNumber(value: true),
            kAudioAggregateDeviceIsStackedKey: NSNumber(value: false),
            kAudioAggregateDeviceMainSubDeviceKey: outputUID as NSString,
            kAudioAggregateDeviceTapAutoStartKey: NSNumber(value: true),
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID] as NSDictionary] as NSArray,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUID, kAudioSubTapDriftCompensationKey: NSNumber(value: true)] as NSDictionary] as NSArray,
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
        for device in self.objects(kAudioHardwarePropertyDevices) where self.string(device, kAudioDevicePropertyDeviceUID)?.hasPrefix(self.aggregateUIDPrefix) == true {
            AudioHardwareDestroyAggregateDevice(device)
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
        self.read(objectID, selector, Unmanaged<CFString>?.none)??.takeRetainedValue() as String?
    }

    private static func objects(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self.system, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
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
        var children = [pid_t](repeating: 0, count: 64)
        while true {
            let bytes = children.withUnsafeMutableBytes { proc_listchildpids(parentPID, $0.baseAddress, Int32($0.count)) }
            let count = Int(bytes) / MemoryLayout<pid_t>.size
            guard bytes >= 0 else { return [] }
            guard count >= children.count else { return Set(children.prefix(count).filter { $0 > 0 }) }
            children += children
        }
    }

    private static func processNames(of pid: pid_t) -> [String] {
        var psn = ProcessSerialNumber()
        guard self.legacyGetProcessForPID(pid, &psn) == noErr else { return [] }
        var info = ProcessInfoRec()
        info.processInfoLength = UInt32(MemoryLayout<ProcessInfoRec>.size)
        let hasLauncher = self.legacyGetProcessInformation(&psn, &info) == noErr
            && (info.processLauncher.highLongOfPSN != 0 || info.processLauncher.lowLongOfPSN != 0)
        return [psn, hasLauncher ? info.processLauncher : nil].compactMap { $0.flatMap(self.processName(for:)) }
    }

    private static func processName(for psn: ProcessSerialNumber) -> String? {
        var psn = psn
        var name: Unmanaged<CFString>?
        guard self.legacyCopyProcessName(&psn, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    @_silgen_name("GetProcessForPID")
    private static func legacyGetProcessForPID(_ pid: pid_t, _ psn: UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

    @_silgen_name("GetProcessInformation")
    private static func legacyGetProcessInformation(_ psn: UnsafeMutablePointer<ProcessSerialNumber>, _ info: UnsafeMutablePointer<ProcessInfoRec>) -> OSErr

    @_silgen_name("CopyProcessName")
    private static func legacyCopyProcessName(_ psn: UnsafeMutablePointer<ProcessSerialNumber>, _ name: UnsafeMutablePointer<Unmanaged<CFString>?>) -> OSStatus
}
