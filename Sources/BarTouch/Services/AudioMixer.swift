import AppKit
import CoreAudio
import Darwin

/// Ses karıştırıcıda bir satır: sesi olan bir uygulama ve ona ait ses süreçleri.
/// Tarayıcılar gibi sesi yardımcı süreçlerden (ör. "Brave Browser Helper") çıkan uygulamaların
/// süreçleri ana uygulamanın altında toplanır.
struct MixerApp: Identifiable, Equatable {
    /// Paket kimliği; yoksa uygulama yolu.
    let id: String
    let name: String
    let path: String
    var processes: [AudioObjectID]
    var isPlaying: Bool
}

/// Gerçek zamanlı ses iş parçacığından kilitsiz okunan kazanç değeri.
final class MixerGain: @unchecked Sendable {
    let pointer = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    init(_ value: Float) { pointer.initialize(to: value) }
    deinit { pointer.deallocate() }
}

enum MixerError: Error {
    case coreAudio(String, OSStatus)
}

/// Bir uygulamanın sesini yakalayıp kazançla yeniden çalan düzenek (macOS 14.2+ süreç dinleme).
///
/// 1. `CATapDescription` ile uygulamanın süreçlerine bir dinleme (tap) açılır; `mutedWhenTapped` sayesinde
///    dinleme sürdükçe uygulamanın kendi sesi susar.
/// 2. Dinleme ve varsayılan çıkış aygıtı özel bir birleşik (aggregate) aygıtta birleştirilir.
/// 3. Birleşik aygıtın IO bloğu yakalanan sesi kazançla çarpıp çıkışa yazar.
/// Dinleme kapanınca (ör. BarTouch kapanınca) uygulamanın sesi kendiliğinden eski hâline döner.
@available(macOS 14.2, *)
final class AppAudioTap: @unchecked Sendable {
    let processes: [AudioObjectID]
    let outputUID: String
    let gain: MixerGain
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "BarTouch.mixer", qos: .userInteractive)

    init(processes: [AudioObjectID], outputUID: String, gain: Float) throws {
        self.processes = processes
        self.outputUID = outputUID
        self.gain = MixerGain(gain)

        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "BarTouch"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        var tap = AudioObjectID(kAudioObjectUnknown)
        try Self.check(AudioHardwareCreateProcessTap(description, &tap), "tap")
        tapID = tap

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "BarTouch Mixer",
            kAudioAggregateDeviceUIDKey: "BarTouch.mixer." + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        do {
            var device = AudioObjectID(kAudioObjectUnknown)
            try Self.check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device), "aggregate")
            aggregateID = device

            let gainPointer = self.gain.pointer
            var proc: AudioDeviceIOProcID?
            try Self.check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, input, _, output, _ in
                AppAudioTap.render(input: input, output: output, gain: gainPointer.pointee)
            }, "ioproc")
            procID = proc
            try Self.check(AudioDeviceStart(device, proc), "start")
        } catch {
            stop()
            throw error
        }
    }

    deinit { stop() }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        aggregateID = kAudioObjectUnknown
        tapID = kAudioObjectUnknown
    }

    /// Yakalanan sesi (birleşik aygıtın son giriş tamponu: dinleme) kazançla çarpıp çıkış tamponlarına yazar.
    /// Biçimler 32 bit kayan noktalıdır; kanal sayıları farklıysa eksik kanallar son kanaldan doldurulur.
    /// Gerçek zamanlı iş parçacığında çalışır: bellek ayırmaz, kilit almaz.
    static func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>, gain: Float) {
        let outs = UnsafeMutableAudioBufferListPointer(output)
        let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let source = ins.last, let sourceData = source.mData, source.mNumberChannels > 0 else {
            for buffer in outs where buffer.mData != nil { memset(buffer.mData, 0, Int(buffer.mDataByteSize)) }
            return
        }
        let inChannels = Int(source.mNumberChannels)
        let inFrames = Int(source.mDataByteSize) / (MemoryLayout<Float>.size * inChannels)
        let src = sourceData.assumingMemoryBound(to: Float.self)
        var channelOffset = 0
        for buffer in outs {
            guard let data = buffer.mData else { continue }
            let channels = Int(max(1, buffer.mNumberChannels))
            let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels)
            let dst = data.assumingMemoryBound(to: Float.self)
            let count = min(frames, inFrames)
            for frame in 0..<count {
                for channel in 0..<channels {
                    let from = min(channelOffset + channel, inChannels - 1)
                    dst[frame * channels + channel] = src[frame * inChannels + from] * gain
                }
            }
            if count < frames {
                memset(dst + count * channels, 0, (frames - count) * channels * MemoryLayout<Float>.size)
            }
            channelOffset += channels
        }
    }

    private static func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else { throw MixerError.coreAudio(step, status) }
    }
}

/// Uygulama başına ses düzeyi (Windows'taki ses karıştırıcı gibi).
/// Bir uygulamanın sesi yalnızca %100'den farklıysa ya da sessizdeyse dinlenir; %100'e dönünce dinleme kapanır.
@MainActor
final class AudioMixer: ObservableObject {
    static let shared = AudioMixer()

    @Published private(set) var apps: [MixerApp] = []
    /// Uygulama kimliği → 0…1 düzey. Kalıcıdır; uygulama yeniden ses çalınca uygulanır.
    @Published private(set) var levels: [String: Float]
    @Published private(set) var muted: Set<String>
    /// Son dinleme hatası (ör. "Sistem sesi kaydı" izni verilmedi).
    @Published private(set) var failure: String?

    static var isSupported: Bool {
        if #available(macOS 14.2, *) { return true }
        return false
    }

    private let defaults: UserDefaults
    private var taps: [String: AnyObject] = [:]
    private var listening = false
    private var icons: [String: NSImage] = [:]
    private static let levelsKey = "mixer.levels", mutedKey = "mixer.muted"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        levels = (defaults.dictionary(forKey: Self.levelsKey) as? [String: Double] ?? [:]).mapValues { Float($0) }
        muted = Set(defaults.stringArray(forKey: Self.mutedKey) ?? [])
    }

    func level(of id: String) -> Float { levels[id] ?? 1 }
    func isMuted(_ id: String) -> Bool { muted.contains(id) }

    func icon(for app: MixerApp) -> NSImage {
        if let cached = icons[app.path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: app.path)
        icons[app.path] = image
        return image
    }

    func setLevel(_ value: Float, for id: String) {
        let v = max(0, min(1, value))
        levels[id] = v
        if v > 0, muted.contains(id) { muted.remove(id) }
        persist()
        apply(id)
    }

    func toggleMute(_ id: String) {
        if muted.contains(id) { muted.remove(id) } else { muted.insert(id) }
        persist()
        apply(id)
    }

    /// Ses süreçlerini yeniden okur; dinlenen uygulamaların süreçleri değiştiyse dinlemeyi yeniler.
    func refresh() {
        guard Self.isSupported else { return }
        startListening()
        let fresh = Self.readApps(excluding: Bundle.main.bundleIdentifier)
        if fresh != apps { apps = fresh }
        for app in fresh { apply(app.id) }
        // Kapanan uygulamaların dinlemeleri bırakılır.
        for id in taps.keys where !fresh.contains(where: { $0.id == id }) { taps[id] = nil }
    }

    private func persist() {
        defaults.set(levels.mapValues { Double($0) }, forKey: Self.levelsKey)
        defaults.set(Array(muted), forKey: Self.mutedKey)
    }

    private func apply(_ id: String) {
        guard #available(macOS 14.2, *) else { return }
        let gain: Float = muted.contains(id) ? 0 : level(of: id)
        guard let app = apps.first(where: { $0.id == id }), gain < 0.999,
              let output = Self.defaultOutputUID() else {
            taps[id] = nil
            return
        }
        if let tap = taps[id] as? AppAudioTap, tap.processes == app.processes, tap.outputUID == output {
            tap.gain.pointer.pointee = gain
            return
        }
        taps[id] = nil
        do {
            taps[id] = try AppAudioTap(processes: app.processes, outputUID: output, gain: gain)
            failure = nil
        } catch {
            Log.audio.error("Mixer tap failed for \(id, privacy: .public): \(String(describing: error), privacy: .public)")
            failure = L("Ses ayarlanamadı. Sistem Ayarları › Gizlilik ve Güvenlik › Ekran ve Sistem Sesi Kaydı'ndan BarTouch'a izin verin.",
                        "Couldn't change the volume. Allow BarTouch in System Settings › Privacy & Security › Screen & System Audio Recording.")
        }
    }

    /// Süreç listesi ya da varsayılan çıkış değişince yeniler (çıkış değişince dinlemeler yeni aygıta taşınır).
    private func startListening() {
        guard !listening else { return }
        listening = true
        let system = AudioObjectID(kAudioObjectSystemObject)
        for selector in [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = Self.address(selector)
            AudioObjectAddPropertyListenerBlock(system, &address, .main) { _, _ in
                MainActor.assumeIsolated { AudioMixer.shared.refresh() }
            }
        }
    }

    // MARK: - CoreAudio okuma

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func readUInt32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var address = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : 0
    }

    static func defaultOutputUID() -> String? {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        var uidAddress = Self.address(kAudioDevicePropertyDeviceUID)
        var uid: Unmanaged<CFString>?
        var uidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &uidAddress, 0, nil, &uidSize, &uid) == noErr,
              let value = uid?.takeRetainedValue() else { return nil }
        return value as String
    }

    /// Sesi olan süreçleri ana uygulamalarına göre gruplar. Arka plan servisleri (uygulama paketi olmayanlar)
    /// ve sessiz yardımcı uygulamalar listelenmez.
    private static func readApps(excluding ownID: String?) -> [MixerApp] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }

        var grouped: [String: MixerApp] = [:]
        for object in objects {
            let pid = pid_t(bitPattern: readUInt32(object, kAudioProcessPropertyPID))
            guard pid > 0, let executable = executablePath(of: pid),
                  let appPath = appBundlePath(forExecutable: executable) else { continue }
            let bundle = Bundle(path: appPath)
            let id = bundle?.bundleIdentifier ?? appPath
            guard id != ownID else { continue }
            let playing = readUInt32(object, kAudioProcessPropertyIsRunningOutput) != 0
            if var existing = grouped[id] {
                existing.processes.append(object)
                existing.isPlaying = existing.isPlaying || playing
                grouped[id] = existing
            } else {
                let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? FileManager.default.displayName(atPath: appPath).replacingOccurrences(of: ".app", with: "")
                grouped[id] = MixerApp(id: id, name: name, path: appPath, processes: [object], isPlaying: playing)
            }
        }
        return grouped.values
            .filter { app in
                app.isPlaying || NSRunningApplication.runningApplications(withBundleIdentifier: app.id)
                    .contains { $0.activationPolicy == .regular }
            }
            .map { app in var a = app; a.processes.sort(); return a }
            .sorted { ($0.isPlaying ? 0 : 1, $0.name.lowercased()) < ($1.isPlaying ? 0 : 1, $1.name.lowercased()) }
    }

    private static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    /// Çalıştırılabilir dosyanın içinde bulunduğu en dıştaki `.app` paketi
    /// (yardımcı süreçler ana uygulamaya bağlansın diye). Paket dışındaki servisler için nil.
    nonisolated static func appBundlePath(forExecutable path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }
}
