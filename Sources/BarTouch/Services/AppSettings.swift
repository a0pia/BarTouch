import AppKit
import ServiceManagement
import SwiftUI
import ApplicationServices
import os
import UniformTypeIdentifiers
import UserNotifications

/// Uygulama dili. "system" macOS'un tercih ettiği dili izler (Türkçe değilse İngilizce).
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, tr, en
    var id: String { rawValue }

    var resolved: AppLanguage {
        guard self == .system else { return self }
        let preferred = Locale.preferredLanguages.first ?? "en"
        return preferred.hasPrefix("tr") ? .tr : .en
    }

    var locale: Locale { Locale(identifier: resolved == .tr ? "tr_TR" : "en_US") }
}

extension Notification.Name {
    static let appLanguageDidChange = Notification.Name("BarTouch.languageDidChange")
}

/// Uygulamanın vurgu rengi: çentik parıltısı, damla, halkalar, göstergeler ve düğmeler.
enum AppTheme: String, CaseIterable, Identifiable {
    case blue, white, ocean, violet, emerald, amber
    var id: String { rawValue }

    /// Kayıtlı değeri okur. Eski "burgundy" (bordo) teması yerini beyaz temaya bıraktı.
    init?(stored: String) {
        self.init(rawValue: stored == "burgundy" ? "white" : stored)
    }

    var title: String {
        switch self {
        case .blue: return L("Mavi", "Blue")
        case .white: return L("Beyaz", "White")
        case .ocean: return L("Okyanus", "Ocean")
        case .violet: return L("Mor", "Violet")
        case .emerald: return L("Zümrüt", "Emerald")
        case .amber: return L("Kehribar", "Amber")
        }
    }

    /// Derin ton (dolgular, seçili öğeler).
    var deepNS: NSColor {
        switch self {
        case .blue: return NSColor(srgbRed: 0.05, green: 0.27, blue: 0.70, alpha: 1)
        // Dolgularda beyaz yazı okunsun diye orta gri.
        case .white: return NSColor(srgbRed: 0.42, green: 0.42, blue: 0.44, alpha: 1)
        case .ocean: return NSColor(srgbRed: 0.05, green: 0.45, blue: 0.75, alpha: 1)
        case .violet: return NSColor(srgbRed: 0.38, green: 0.16, blue: 0.72, alpha: 1)
        case .emerald: return NSColor(srgbRed: 0.04, green: 0.45, blue: 0.30, alpha: 1)
        case .amber: return NSColor(srgbRed: 0.62, green: 0.32, blue: 0.02, alpha: 1)
        }
    }

    /// Parlak ton (ışımalar, siyah üstünde okunması gereken çizgiler).
    var glowNS: NSColor {
        switch self {
        case .blue: return NSColor(srgbRed: 0.27, green: 0.58, blue: 1.00, alpha: 1)
        case .white: return NSColor(srgbRed: 0.96, green: 0.96, blue: 0.98, alpha: 1)
        case .ocean: return NSColor(srgbRed: 0.25, green: 0.85, blue: 1.00, alpha: 1)
        case .violet: return NSColor(srgbRed: 0.72, green: 0.48, blue: 1.00, alpha: 1)
        case .emerald: return NSColor(srgbRed: 0.25, green: 0.90, blue: 0.62, alpha: 1)
        case .amber: return NSColor(srgbRed: 1.00, green: 0.70, blue: 0.22, alpha: 1)
        }
    }

    /// Parıltılarda ikinci renk (ışık iki ton arasında gidip gelir).
    var secondNS: NSColor {
        switch self {
        case .blue: return NSColor(srgbRed: 0.40, green: 0.82, blue: 1.00, alpha: 1)
        case .white: return NSColor(srgbRed: 0.74, green: 0.76, blue: 0.80, alpha: 1)
        case .ocean: return NSColor(srgbRed: 0.65, green: 0.45, blue: 1.00, alpha: 1)
        case .violet: return NSColor(srgbRed: 0.95, green: 0.45, blue: 0.85, alpha: 1)
        case .emerald: return NSColor(srgbRed: 0.55, green: 0.95, blue: 0.35, alpha: 1)
        case .amber: return NSColor(srgbRed: 1.00, green: 0.45, blue: 0.25, alpha: 1)
        }
    }
}

/// Seçili temanın renkleri; her yerden okunabilir.
enum Theme {
    static var current: AppTheme { AppSettings.currentTheme }
    static var deep: Color { Color(nsColor: current.deepNS) }
    static var glow: Color { Color(nsColor: current.glowNS) }
    static var second: Color { Color(nsColor: current.secondNS) }
}

/// Seçili uygulama dilinin yerel ayarı. `Date.formatted(...)` ortamdaki değil işlemin yerel ayarını
/// kullandığı için tarih metinleri bununla biçimlendirilir (yoksa uygulama İngilizceyken ay adları
/// sistem diline göre Türkçe çıkar).
var appLocale: Locale { AppSettings.currentLanguage.locale }

extension Date {
    /// Yalnızca saat (ör. 14:05 / 2:05 PM), uygulama dilinde.
    var appTime: String { formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: appLocale)) }
}

/// Metni seçili dile göre döndürür: `L("Ayarlar", "Settings")`.
func L(_ tr: String, _ en: String) -> String {
    AppSettings.currentLanguage == .tr ? tr : en
}

/// Türkçede "%42", İngilizcede "42%".
func percentText(_ value: Int) -> String { L("%\(value)", "\(value)%") }

/// Kullanıcı ayarları; hepsi UserDefaults'ta saklanır.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    enum OpenMode: String, CaseIterable, Identifiable {
        /// Fare çentikte bekleyince açılır.
        case hover
        /// Yalnızca tıklayınca açılır.
        case click
        var id: String { rawValue }
    }

    enum MotionLevel: String, CaseIterable, Identifiable {
        /// Tüm animasyonlar.
        case full
        /// Esneme yok, sürekli dönen süsler yok; geçişler kalır.
        case reduced
        /// Yalnızca kısa solmalar.
        case minimal
        var id: String { rawValue }
    }

    /// Çentiği olmayan ekranda kapalı şeklin davranışı.
    enum NotchlessMode: String, CaseIterable, Identifiable {
        case always, onHover, hidden
        var id: String { rawValue }
    }

    /// Çentiğin gösterileceği ekran(lar).
    enum ScreenMode: String, CaseIterable, Identifiable {
        case internalDisplay, followMouse, allDisplays
        var id: String { rawValue }
    }

    private let defaults: UserDefaults

    /// `L(...)` her çizimde çağrıldığı için ana aktörden bağımsız, hızlı okunur kopya.
    nonisolated private static let currentValues = OSAllocatedUnfairLock(initialState: (
        // Varsayılan dil İngilizce; Türkçe (ya da sistem dili) ayarlardan seçilir.
        language: AppLanguage(rawValue: UserDefaults.standard.string(forKey: "settings.language") ?? "")?.resolved ?? AppLanguage.en,
        theme: AppTheme(stored: UserDefaults.standard.string(forKey: "settings.theme") ?? "") ?? .blue
    ))

    nonisolated static var currentLanguage: AppLanguage {
        get { currentValues.withLock { $0.language } }
        set { currentValues.withLock { $0.language = newValue } }
    }

    nonisolated static var currentTheme: AppTheme {
        get { currentValues.withLock { $0.theme } }
        set { currentValues.withLock { $0.theme = newValue } }
    }

    @Published var theme: AppTheme {
        didSet {
            defaults.set(theme.rawValue, forKey: "settings.theme")
            Self.currentTheme = theme
        }
    }
    /// Kapalı çentiğin üzerinde yana kaydırma / fare tekerleği sesi ayarlar.
    @Published var scrollAdjustsVolume: Bool { didSet { defaults.set(scrollAdjustsVolume, forKey: "settings.scrollVolume") } }

    @Published var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: "settings.language")
            Self.currentLanguage = language.resolved
            // Metni önceden hesaplayıp saklayan servisler (ör. duvar kağıdı durumu) yenilensin.
            NotificationCenter.default.post(name: .appLanguageDidChange, object: nil)
        }
    }
    @Published var openMode: OpenMode { didSet { defaults.set(openMode.rawValue, forKey: "settings.openMode") } }
    /// Fare çentikte bu kadar bekleyince panel açılır (sn).
    @Published var dwellDuration: Double { didSet { defaults.set(dwellDuration, forKey: "settings.dwell") } }
    /// Fare panelden çıktıktan sonra kapanmadan önceki bekleme (sn).
    @Published var closeDelay: Double { didSet { defaults.set(closeDelay, forKey: "settings.closeDelay") } }
    /// Açık panelin siyah katmanının opaklığı (0,5…1).
    @Published var panelOpacity: Double { didSet { defaults.set(panelOpacity, forKey: "settings.panelOpacity") } }
    @Published var motion: MotionLevel {
        didSet {
            defaults.set(motion.rawValue, forKey: "settings.motion")
            MotionPolicy.shared.level = motion
        }
    }
    /// Gizlenen sekmeler (rawValue).
    @Published var hiddenTabs: Set<String> { didSet { defaults.set(Array(hiddenTabs), forKey: "settings.hiddenTabs") } }
    /// Ses/parlaklık değişince çentikte seviye göstergesi.
    @Published var showsLevelHUD: Bool { didSet { defaults.set(showsLevelHUD, forKey: "settings.levelHUD") } }
    /// Takvim etkinliğinden bu kadar dakika önce çentikte uyarı (0 = kapalı).
    @Published var calendarAlertMinutes: Int { didSet { defaults.set(calendarAlertMinutes, forKey: "settings.calendarAlert") } }
    @Published var pomodoroWork: Int { didSet { defaults.set(pomodoroWork, forKey: "settings.pomodoroWork") } }
    @Published var pomodoroBreak: Int { didSet { defaults.set(pomodoroBreak, forKey: "settings.pomodoroBreak") } }
    @Published var pomodoroLongBreak: Int { didSet { defaults.set(pomodoroLongBreak, forKey: "settings.pomodoroLongBreak") } }
    /// Bir sonraki kısa/uzun mola otomatik başlasın mı?
    @Published var pomodoroAutoAdvance: Bool { didSet { defaults.set(pomodoroAutoAdvance, forKey: "settings.pomodoroAuto") } }

    /// İki parmakla aşağı kaydırma ya da çift tıklama ekran görüntüsü aracını açar.
    @Published var swipeOpensScreenshot: Bool { didSet { defaults.set(swipeOpensScreenshot, forKey: "settings.swipeScreenshot") } }
    @Published var screenMode: ScreenMode { didSet { defaults.set(screenMode.rawValue, forKey: "settings.screenMode") } }
    @Published var notchlessMode: NotchlessMode { didSet { defaults.set(notchlessMode.rawValue, forKey: "settings.notchless") } }
    /// Tam ekran uygulamalarda fareyi üste götürmek paneli açmasın.
    @Published var disabledInFullScreen: Bool { didSet { defaults.set(disabledInFullScreen, forKey: "settings.noFullScreen") } }
    /// Zamanlayıcı bitince sistem bildirimi de gönderilsin.
    /// ⌃⌥V ve ⌃⌥N genel kısayolları.
    @Published var globalShortcuts: Bool {
        didSet {
            defaults.set(globalShortcuts, forKey: "settings.globalShortcuts")
            if globalShortcuts { GlobalHotKeys.shared.register() } else { GlobalHotKeys.shared.unregister() }
        }
    }
    /// Pano öğesine tıklayınca öndeki uygulamaya ⌘V gönderilsin (Erişilebilirlik izni gerekir).
    @Published var clipboardPastes: Bool {
        didSet {
            defaults.set(clipboardPastes, forKey: "settings.clipboardPastes")
            if clipboardPastes { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
        }
    }
    @Published var timerSystemNotification: Bool {
        didSet {
            defaults.set(timerSystemNotification, forKey: "settings.timerNotification")
            if timerSystemNotification, Bundle.main.bundleIdentifier != nil {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
        }
    }
    @Published var checksForUpdates: Bool { didSet { defaults.set(checksForUpdates, forKey: "settings.updates") } }
    /// Pano geçmişi diske yazılsın mı?
    @Published var clipboardSavesHistory: Bool {
        didSet {
            defaults.set(clipboardSavesHistory, forKey: "settings.clipboardSaves")
            ClipboardHistory.shared.savesToDisk = clipboardSavesHistory
        }
    }
    @Published var clipboardPaused: Bool { didSet { defaults.set(clipboardPaused, forKey: "settings.clipboardPaused") } }
    /// Bu uygulamalar öndeyken kopyalananlar kaydedilmez (paket kimlikleri).
    @Published var clipboardExcludedApps: Set<String> {
        didSet { defaults.set(Array(clipboardExcludedApps), forKey: "settings.clipboardExcluded") }
    }
    private static let defaultExcludedApps = ["com.apple.keychainaccess", "com.apple.Passwords",
                                              "com.1password.1password", "com.bitwarden.desktop"]

    init(defaults d: UserDefaults = .standard) {
        defaults = d
        language = AppLanguage(rawValue: d.string(forKey: "settings.language") ?? "") ?? .en
        theme = Self.currentTheme
        scrollAdjustsVolume = d.object(forKey: "settings.scrollVolume") as? Bool ?? true
        openMode = OpenMode(rawValue: d.string(forKey: "settings.openMode") ?? "") ?? .hover
        dwellDuration = d.object(forKey: "settings.dwell") as? Double ?? 1.0
        closeDelay = d.object(forKey: "settings.closeDelay") as? Double ?? 1.2
        panelOpacity = d.object(forKey: "settings.panelOpacity") as? Double ?? 0.82
        motion = MotionLevel(rawValue: d.string(forKey: "settings.motion") ?? "") ?? .full
        hiddenTabs = Set(d.stringArray(forKey: "settings.hiddenTabs") ?? ["mirror"])
        showsLevelHUD = d.object(forKey: "settings.levelHUD") as? Bool ?? true
        calendarAlertMinutes = d.object(forKey: "settings.calendarAlert") as? Int ?? 5
        pomodoroWork = d.object(forKey: "settings.pomodoroWork") as? Int ?? 25
        pomodoroBreak = d.object(forKey: "settings.pomodoroBreak") as? Int ?? 5
        pomodoroLongBreak = d.object(forKey: "settings.pomodoroLongBreak") as? Int ?? 15
        pomodoroAutoAdvance = d.object(forKey: "settings.pomodoroAuto") as? Bool ?? true
        swipeOpensScreenshot = d.object(forKey: "settings.swipeScreenshot") as? Bool ?? true
        screenMode = ScreenMode(rawValue: d.string(forKey: "settings.screenMode") ?? "") ?? .internalDisplay
        notchlessMode = NotchlessMode(rawValue: d.string(forKey: "settings.notchless") ?? "") ?? .always
        disabledInFullScreen = d.bool(forKey: "settings.noFullScreen")
        globalShortcuts = d.object(forKey: "settings.globalShortcuts") as? Bool ?? true
        clipboardPastes = d.bool(forKey: "settings.clipboardPastes")
        timerSystemNotification = d.bool(forKey: "settings.timerNotification")
        checksForUpdates = d.object(forKey: "settings.updates") as? Bool ?? true
        clipboardSavesHistory = d.object(forKey: "settings.clipboardSaves") as? Bool ?? true
        clipboardPaused = d.bool(forKey: "settings.clipboardPaused")
        clipboardExcludedApps = Set(d.stringArray(forKey: "settings.clipboardExcluded") ?? Self.defaultExcludedApps)
        MotionPolicy.shared.level = motion
    }

    // MARK: - Yedekleme

    struct BackupError: Error {}

    /// Yalnızca `settings.` ile başlayan anahtarlar yedeklenir; pano, raf ve notlar yedeğe girmez.
    nonisolated static func exportSettings(from defaults: UserDefaults = .standard) throws -> Data {
        let all = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("settings.") }
        return try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys])
    }

    nonisolated static func importSettings(_ data: Data, into defaults: UserDefaults = .standard) throws {
        guard let values = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw BackupError() }
        for (key, value) in values where key.hasPrefix("settings.") { defaults.set(value, forKey: key) }
    }

    func exportToFile() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "BarTouch-settings.json"
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? Self.exportSettings().write(to: url, options: .atomic)
        }
    }

    /// Ayarlar yazıldıktan sonra uygulama yeniden başlatılır; tüm denetimler yeni değerlerle açılır.
    func importFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try Self.importSettings(Data(contentsOf: url))
            } catch {
                Log.system.error("Ayarlar içe aktarılamadı: \(error.localizedDescription, privacy: .public)")
                MainActor.assumeIsolated { AppSettings.shared.lastError = L("Bu dosya BarTouch ayarları içermiyor.", "This file doesn't contain BarTouch settings.") }
                return
            }
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "sleep 1; open \"$0\"", Bundle.main.bundlePath]
            try? relaunch.run()
            NSApp.terminate(nil)
        }
    }

    // MARK: - Girişte başlat

    /// Girişte başlatma ayarlanamazsa ayar satırının altında gösterilir.
    @Published private(set) var lastError: String?

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            lastError = nil
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                lastError = error.localizedDescription
                Log.system.error("Girişte başlatma ayarlanamadı: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
