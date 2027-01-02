import CoreAudio
import Foundation

/// Whether another app listens and plays at the same time, as in a call.
enum Call {
    static var isOn: Bool {
        apps().contains { app in
            value(app, kAudioProcessPropertyPID, pid_t(0)) != getpid()
                && value(app, kAudioProcessPropertyIsRunningInput, UInt32(0)) == 1 && value(app, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1
        }
    }

    private static func address(_ name: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: name, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func apps() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var name = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &name, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &name, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func value<Value: BitwiseCopyable>(_ id: AudioObjectID, _ name: AudioObjectPropertySelector, _ empty: Value) -> Value {
        var name = address(name), value = empty, size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(id, &name, 0, nil, &size, &value) == noErr ? value : empty
    }
}
