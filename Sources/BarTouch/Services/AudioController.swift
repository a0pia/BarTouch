import AppKit
import CoreAudio
import AudioToolbox
import Foundation

struct AudioDevice: Identifiable, Equatable {
    let id: AudioObjectID
    let name: String
    let transport: UInt32

    var symbol: String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return name.localizedCaseInsensitiveContains("airpods") ? "airpods" : "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeUSB: return "cable.connector"
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        default: return "speaker.wave.2"
        }
    }
}

/// Varsayılan çıkış aygıtının sesini ve sistemin ses çıkışını CoreAudio ile yönetir.
@MainActor
final class AudioController: ObservableObject {
    static let shared = AudioController()

    @Published private(set) var volume: Float = 0
    @Published private(set) var isMuted = false
    @Published private(set) var canSetVolume = false
    @Published private(set) var outputs: [AudioDevice] = []
    @Published private(set) var currentOutput: AudioObjectID = 0

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private init() { refresh() }

    func refresh() {
        currentOutput = Self.get(Self.system, kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        var volumeAddr = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        var settable = DarwinBoolean(false)
        canSetVolume = AudioObjectIsPropertySettable(currentOutput, &volumeAddr, &settable) == noErr && settable.boolValue
        volume = Self.get(currentOutput, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput) ?? 0
        isMuted = (Self.get(currentOutput, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput) as UInt32? ?? 0) != 0
        outputs = Self.outputDevices()
    }

    func setVolume(_ v: Float) {
        let value = max(0, min(1, v))
        volume = value
        Self.set(currentOutput, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput, value)
        if isMuted && value > 0 { setMuted(false) }
    }

    /// Varsayılan çıkışın sesini o anki değerden göreli değiştirir (çentikte kaydırma için).
    /// Yalnızca sesi okur/yazar; aygıt listesini yenilemez.
    func adjustVolume(by delta: Float) {
        let device: AudioObjectID = Self.get(Self.system, kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        guard device != 0 else { return }
        currentOutput = device
        let current: Float = Self.get(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput) ?? volume
        let value = max(0, min(1, current + delta))
        volume = value
        Self.set(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput, value)
        let muted = (Self.get(device, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput) as UInt32? ?? 0) != 0
        if muted && delta > 0 { setMuted(false) }
        // Uçlara gelince trackpad'de hafif tık.
        if (value == 0 || value == 1) && value != current {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    /// Sesi doğrudan belirli bir değere ayarlar (seviye çubuğunu sürükleyince).
    func setVolumeDirect(_ v: Float) {
        let device: AudioObjectID = Self.get(Self.system, kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        guard device != 0 else { return }
        currentOutput = device
        setVolume(v)
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        Self.set(currentOutput, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, UInt32(muted ? 1 : 0))
    }

    func select(_ device: AudioDevice) {
        Self.set(Self.system, kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, device.id)
        refresh()
    }

    // MARK: - CoreAudio yardımcıları

    private static func outputDevices() -> [AudioDevice] {
        var addr = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }

        return ids.compactMap { id in
            var streams = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { return nil }
            let transport: UInt32 = get(id, kAudioDevicePropertyTransportType) ?? 0
            guard transport != kAudioDeviceTransportTypeAggregate, let name = name(of: id) else { return nil }
            return AudioDevice(id: id, name: name, transport: transport)
        }
    }

    private static func name(of id: AudioObjectID) -> String? {
        var addr = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func get<T: BitwiseCopyable>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var addr = address(selector, scope)
        var size = UInt32(MemoryLayout<T>.size)
        let ptr = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { ptr.deallocate() }
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, ptr) == noErr else { return nil }
        return ptr.pointee
    }

    private static func set<T: BitwiseCopyable>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               _ scope: AudioObjectPropertyScope, _ value: T) {
        var addr = address(selector, scope)
        var v = value
        AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<T>.size), &v)
    }
}
