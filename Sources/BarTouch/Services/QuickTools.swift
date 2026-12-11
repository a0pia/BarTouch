import AppKit
@preconcurrency import AVFoundation
import IOKit.pwr_mgt

// MARK: - Hızlı ayarlar

/// Karanlık mod, uyumayı engelleme, masaüstü simgeleri ve Odak (Kısayollar üzerinden).
@MainActor
final class QuickSettings: ObservableObject {
    static let shared = QuickSettings()

    /// Odak modunu açıp kapatan, kullanıcının Kısayollar'da oluşturduğu kısayolun adı.
    nonisolated static let focusShortcutName = "BarTouch Focus"

    @Published private(set) var isDark = QuickSettings.readDark()
    @Published private(set) var keepAwake = false
    @Published private(set) var desktopIconsHidden = QuickSettings.readDesktopHidden()
    /// nil: henüz bakılmadı.
    @Published private(set) var focusShortcutExists: Bool?
    @Published private(set) var lastError: String?

    private var assertion: IOPMAssertionID = 0

    private init() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { QuickSettings.shared.isDark = QuickSettings.readDark() }
        }
    }

    private static func readDark() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    private static func readDesktopHidden() -> Bool {
        (CFPreferencesCopyAppValue("CreateDesktop" as CFString, "com.apple.finder" as CFString) as? Bool) == false
    }

    func toggleDarkMode() {
        isDark.toggle()
        AppleScript.run("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode") { result in
            if case .failure(let error) = result {
                let settings = QuickSettings.shared
                settings.isDark = QuickSettings.readDark()
                settings.lastError = error.code == -1743
                    ? L("Sistem Ayarları › Gizlilik › Otomasyon'dan BarTouch'a System Events izni verin.",
                        "Allow BarTouch to control System Events in System Settings › Privacy › Automation.")
                    : error.message
            }
        }
    }

    func toggleKeepAwake() {
        if keepAwake {
            IOPMAssertionRelease(assertion)
            assertion = 0
            keepAwake = false
        } else {
            let ok = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "BarTouch: Mac uyanık tutuluyor" as CFString, &assertion)
            keepAwake = ok == kIOReturnSuccess
        }
    }

    /// Kullanıcı ayarı dışarıdan (ör. Terminal) değiştirmiş olabilir.
    func syncDesktopIcons() {
        desktopIconsHidden = Self.readDesktopHidden()
    }

    /// Finder ayarını değiştirip Finder'ı yeniden başlatır (masaüstü simgeleri birkaç saniyede kaybolur/gelir).
    /// Finder zorla kapatılmaz: süren bir kopyalama varsa kendi uyarısını gösterir.
    func toggleDesktopIcons() {
        guard confirmFinderRestart() else { return }
        let hide = !desktopIconsHidden
        desktopIconsHidden = hide
        DispatchQueue.global(qos: .userInitiated).async {
            Self.run("/usr/bin/defaults", ["write", "com.apple.finder", "CreateDesktop", "-bool", hide ? "false" : "true"])
            AppleScript.run("tell application \"Finder\" to quit") { result in
                switch result {
                case .success:
                    QuickSettings.shared.relaunchFinder(attemptsLeft: 20)
                case .failure(let error):
                    QuickSettings.shared.lastError = error.code == -1743
                        ? L("Sistem Ayarları › Gizlilik › Otomasyon'dan BarTouch'a Finder izni verin.",
                            "Allow BarTouch to control Finder in System Settings › Privacy › Automation.")
                        : error.message
                }
            }
        }
    }

    /// Finder'ın kapanmasını bekleyip yeniden açar; kapanmadıysa (kullanıcı vazgeçti) dokunmaz.
    private func relaunchFinder(attemptsLeft: Int) {
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").isEmpty {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
        } else if attemptsLeft > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                QuickSettings.shared.relaunchFinder(attemptsLeft: attemptsLeft - 1)
            }
        }
    }

    private func confirmFinderRestart() -> Bool {
        let key = "quick.desktopIconsConfirmed"
        if UserDefaults.standard.bool(forKey: key) { return true }
        let alert = NSAlert()
        alert.messageText = L("Finder yeniden başlatılacak", "Finder will restart")
        alert.informativeText = L("Açık Finder pencereleri kapanacak.", "Open Finder windows will close.")
        alert.addButton(withTitle: L("Devam", "Continue"))
        alert.addButton(withTitle: L("Vazgeç", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        UserDefaults.standard.set(true, forKey: key)
        return true
    }

    private var focusCheckedAt = Date.distantPast

    func checkFocusShortcut() {
        // Bulunduysa 5 dakika yeniden sorulmaz; bulunmadıysa kullanıcı az önce oluşturmuş olabilir.
        if focusShortcutExists == true, Date().timeIntervalSince(focusCheckedAt) < 300 { return }
        focusCheckedAt = Date()
        DispatchQueue.global(qos: .utility).async {
            let output = Self.run("/usr/bin/shortcuts", ["list"]) ?? ""
            let exists = output.split(separator: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == Self.focusShortcutName }
            DispatchQueue.main.async { MainActor.assumeIsolated { QuickSettings.shared.focusShortcutExists = exists } }
        }
    }

    func toggleFocus() {
        guard focusShortcutExists == true else {
            // Kısayol yoksa Kısayollar uygulamasını açıp kullanıcıya nasıl kurulacağını göster.
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            Self.run("/usr/bin/shortcuts", ["run", Self.focusShortcutName])
        }
    }

    @discardableResult
    nonisolated private static func run(_ path: String, _ args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - Renk seçici

@MainActor
final class ColorPickerStore: ObservableObject {
    static let shared = ColorPickerStore()

    /// Son seçilen renkler (#RRGGBB), en yeni önce.
    @Published private(set) var recent: [String] = UserDefaults.standard.stringArray(forKey: "colorPicker.recent") ?? []
    @Published private(set) var justCopied: String?

    /// Ekrandan renk seçtirir; seçilen rengin HEX kodu panoya kopyalanır.
    func pick() {
        NSColorSampler().show { color in
            guard let color else { return }
            MainActor.assumeIsolated { ColorPickerStore.shared.picked(color) }
        }
    }

    private func picked(_ color: NSColor) {
        let hex = Self.hex(color)
        recent.removeAll { $0 == hex }
        recent.insert(hex, at: 0)
        if recent.count > 10 { recent.removeLast(recent.count - 10) }
        UserDefaults.standard.set(recent, forKey: "colorPicker.recent")
        copy(hex)
    }

    func copy(_ hex: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hex, forType: .string)
        justCopied = hex
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if ColorPickerStore.shared.justCopied == hex { ColorPickerStore.shared.justCopied = nil }
        }
    }

    func clear() {
        recent = []
        UserDefaults.standard.removeObject(forKey: "colorPicker.recent")
    }

    static func hex(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? color
        let r = Int((c.redComponent * 255).rounded()), g = Int((c.greenComponent * 255).rounded()), b = Int((c.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }

    static func color(_ hex: String) -> NSColor {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Ayna (kamera)

/// Ayna sekmesi açıkken ön kamerayı çalıştırır; sekmeden çıkınca kamera hemen kapanır.
@MainActor
final class CameraMirror: ObservableObject {
    static let shared = CameraMirror()

    enum Status { case idle, running, denied, unavailable }

    @Published private(set) var status: Status = .idle
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "BarTouch.Camera")
    private var configured = false
    private var wanted = false

    func start() {
        wanted = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        let mirror = CameraMirror.shared
                        if granted { if mirror.wanted { mirror.run() } } else { mirror.status = .denied }
                    }
                }
            }
        default:
            status = .denied
        }
    }

    func stop() {
        wanted = false
        guard status == .running else { return }
        status = .idle
        let session = session
        queue.async { session.stopRunning() }
    }

    private func run() {
        if !configured {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
                status = .unavailable
                return
            }
            configured = true
            let session = session
            nonisolated(unsafe) let handedOver = input
            queue.async {
                session.beginConfiguration()
                session.sessionPreset = .high
                session.addInput(handedOver)
                session.commitConfiguration()
            }
        }
        status = .running
        let session = session
        queue.async { session.startRunning() }
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
    }
}
