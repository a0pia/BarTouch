import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics

/// Ses, ekran parlaklığı ya da klavye ışığının o anki seviyesi.
struct LevelReading: Equatable {
    enum Kind: String { case volume, brightness, keyboard }

    var kind: Kind
    /// 0…1
    var level: Float
    var muted = false

    var symbol: String {
        switch kind {
        case .volume:
            if muted || level == 0 { return "speaker.slash.fill" }
            return level < 0.33 ? "speaker.wave.1.fill" : level < 0.66 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        case .brightness:
            return level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .keyboard:
            return level == 0 ? "light.min" : "light.max"
        }
    }

    var title: String {
        switch kind {
        case .volume: return L("Ses", "Volume")
        case .brightness: return L("Parlaklık", "Brightness")
        case .keyboard: return L("Klavye ışığı", "Keyboard light")
        }
    }
}

/// Ses seviyesini CoreAudio dinleyicileriyle (her değişiklik, hangi yoldan gelirse gelsin),
/// ekran parlaklığı ve klavye ışığını ise parlaklık tuşlarına basılınca okur.
/// Ek izin gerektirmez; macOS'in kendi göstergesi de görünmeye devam eder.
@MainActor
final class LevelMonitor {
    static let shared = LevelMonitor()

    var onChange: ((LevelReading) -> Void)?

    private var device: AudioObjectID = 0
    private var lastVolume: Float = -1
    private var lastMuted = false
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var monitors: [Any] = []
    private var started = false

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    func start() {
        guard !started else { return }
        started = true

        let onDevice: AudioObjectPropertyListenerBlock = { _, _ in
            MainActor.assumeIsolated { LevelMonitor.shared.attachToDefaultDevice() }
        }
        deviceListener = onDevice
        AudioObjectAddPropertyListenerBlock(Self.system, &Self.defaultDeviceAddress, .main, onDevice)
        attachToDefaultDevice()

        // Parlaklık ve klavye ışığı tuşları "systemDefined" olay olarak gelir.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined, handler: { event in
            MainActor.assumeIsolated { LevelMonitor.shared.handleMediaKey(event) }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .systemDefined, handler: { event in
            MainActor.assumeIsolated { LevelMonitor.shared.handleMediaKey(event) }
            return event
        }) { monitors.append(m) }
    }

    /// Gösterge sürüklenince ilgili seviyeyi ayarlar ve göstergeyi günceller.
    func set(_ kind: LevelReading.Kind, to value: Float) {
        let v = max(0, min(1, value))
        switch kind {
        case .volume:
            // Ses dinleyicisi değişikliği zaten bildirir.
            AudioController.shared.setVolumeDirect(v)
        case .brightness:
            if DisplayBrightness.set(v) { onChange?(LevelReading(kind: .brightness, level: v)) }
        case .keyboard:
            KeyboardBacklight.shared.setBrightness(v)
            onChange?(LevelReading(kind: .keyboard, level: v))
        }
    }

    /// Sesi göreli değiştirir (çentikte kaydırma).
    func nudgeVolume(by delta: Float) {
        AudioController.shared.adjustVolume(by: delta)
    }

    // MARK: - Ses

    private func attachToDefaultDevice() {
        if let listener = volumeListener, device != 0 {
            AudioObjectRemovePropertyListenerBlock(device, &Self.volumeAddress, .main, listener)
            AudioObjectRemovePropertyListenerBlock(device, &Self.muteAddress, .main, listener)
        }
        device = Self.read(Self.system, &Self.defaultDeviceAddress) ?? 0
        guard device != 0 else { return }
        // Aygıt değişince gösterge açılmasın; yalnızca sonraki değişiklikler gösterilir.
        lastVolume = Self.read(device, &Self.volumeAddress) ?? -1
        lastMuted = (Self.read(device, &Self.muteAddress) as UInt32? ?? 0) != 0

        let listener: AudioObjectPropertyListenerBlock = { _, _ in
            MainActor.assumeIsolated { LevelMonitor.shared.volumeChanged() }
        }
        volumeListener = listener
        AudioObjectAddPropertyListenerBlock(device, &Self.volumeAddress, .main, listener)
        AudioObjectAddPropertyListenerBlock(device, &Self.muteAddress, .main, listener)
    }

    private func volumeChanged() {
        guard let volume: Float = Self.read(device, &Self.volumeAddress) else { return }
        let muted = (Self.read(device, &Self.muteAddress) as UInt32? ?? 0) != 0
        guard abs(volume - lastVolume) > 0.001 || muted != lastMuted else { return }
        lastVolume = volume
        lastMuted = muted
        onChange?(LevelReading(kind: .volume, level: volume, muted: muted))
    }

    private static func read<T>(_ id: AudioObjectID, _ address: inout AudioObjectPropertyAddress) -> T? {
        var size = UInt32(MemoryLayout<T>.size)
        let ptr = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { ptr.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, ptr) == noErr else { return nil }
        return ptr.pointee
    }

    // MARK: - Parlaklık ve klavye ışığı

    private enum Key: Int {
        case brightnessUp = 2, brightnessDown = 3
        case illuminationUp = 21, illuminationDown = 22, illuminationToggle = 23
    }

    private func handleMediaKey(_ event: NSEvent) {
        guard event.subtype.rawValue == 8 else { return }
        let code = (event.data1 & 0xFFFF0000) >> 16
        let isDown = ((event.data1 & 0xFF00) >> 8) == 0xA
        guard isDown, let key = Key(rawValue: code) else { return }

        switch key {
        case .brightnessUp, .brightnessDown:
            // Sistem parlaklığı yumuşak geçişle değiştirir; iki kez okuyup son değere akarız.
            for delay in [0.06, 0.3] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    guard let level = DisplayBrightness.read() else { return }
                    LevelMonitor.shared.onChange?(LevelReading(kind: .brightness, level: level))
                }
            }
        case .illuminationUp, .illuminationDown, .illuminationToggle:
            for delay in [0.08, 0.35] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    let keyboard = KeyboardBacklight.shared
                    keyboard.refresh()
                    guard keyboard.isAvailable else { return }
                    LevelMonitor.shared.onChange?(LevelReading(kind: .keyboard, level: keyboard.brightness))
                }
            }
        }
    }
}

/// Dahili ekranın parlaklığını özel DisplayServices çerçevesinden okur.
enum DisplayBrightness {
    private typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (UInt32, Float) -> Int32

    nonisolated(unsafe) private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    private static let setter: SetBrightness? = {
        guard let handle, let sym = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(sym, to: SetBrightness.self)
    }()

    private static var builtInDisplay: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        CGGetActiveDisplayList(8, &ids, &count)
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    /// Dahili ekranın parlaklığını ayarlar (seviye çubuğunu sürükleyince).
    @discardableResult
    static func set(_ value: Float) -> Bool {
        guard let setter else { return false }
        return setter(builtInDisplay, max(0, min(1, value))) == 0
    }

    private static let getter: GetBrightness? = {
        guard let handle, let sym = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: GetBrightness.self)
    }()

    static func read() -> Float? {
        guard let getter else { return nil }
        var value: Float = 0
        guard getter(builtInDisplay, &value) == 0 else { return nil }
        return max(0, min(1, value))
    }
}
