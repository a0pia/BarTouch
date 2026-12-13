import AppKit
import AVFoundation
import IOKit.ps

extension Notification.Name {
    static let powerSourceChanged = Notification.Name("BarTouch.wallpaperPowerSourceChanged")
}

/// Duvar kağıdının kalıcı tercihleri. Eski LiveWallpaper uygulamasının ayarları ilk açılışta devralınır.
enum WallpaperSettings {
    nonisolated(unsafe) private static let defaults = UserDefaults.standard

    static var videoPath: String? {
        get { defaults.string(forKey: "wallpaper.videoPath") }
        set { defaults.set(newValue, forKey: "wallpaper.videoPath") }
    }

    static var userPaused: Bool {
        get { defaults.bool(forKey: "wallpaper.userPaused") }
        set { defaults.set(newValue, forKey: "wallpaper.userPaused") }
    }

    /// Kapalıyken video penceresi ve oynatıcı tamamen kaldırılır; macOS'in kendi duvar kağıdı görünür.
    static var isEnabled: Bool {
        get { defaults.object(forKey: "wallpaper.enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "wallpaper.enabled") }
    }

    /// Varsayılan olarak açık: pildeyken video oynatmak şarjı hızla tüketir.
    static var pauseOnBattery: Bool {
        get { defaults.object(forKey: "wallpaper.pauseOnBattery") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "wallpaper.pauseOnBattery") }
    }

    static func migrateFromLiveWallpaper() {
        guard !defaults.bool(forKey: "wallpaper.migrated") else { return }
        defaults.set(true, forKey: "wallpaper.migrated")
        guard let old = UserDefaults(suiteName: "dev.a0pia.livewallpaper") else { return }
        if let path = old.string(forKey: "videoPath") { videoPath = path }
        userPaused = old.bool(forKey: "userPaused")
        if let battery = old.object(forKey: "pauseOnBattery") as? Bool { pauseOnBattery = battery }
    }
}

/// Tek bir video oynatıcıyı tüm ekranlardaki masaüstü pencerelerine bağlar ve
/// oynatmanın ne zaman duraklatılacağına karar verir.
@MainActor
final class WallpaperController: NSObject, ObservableObject {
    static let shared = WallpaperController()

    // Tek oynatıcı, birden çok AVPlayerLayer: video bir kez çözülür, her ekranda gösterilir.
    private let player = AVQueuePlayer()
    /// Sekmedeki canlı önizleme aynı oynatıcıyı kullanır; video ikinci kez çözülmez.
    var previewPlayer: AVPlayer { player }
    /// Sekmedeki önizleme açıkken masaüstü kapalı olsa da video oynar.
    var previewVisible = false {
        didSet { if previewVisible != oldValue { updatePlayback() } }
    }
    private var looper: AVPlayerLooper?
    // Videonun yanında "<ad>-ultrawide.<uzantı>" varsa geniş ekranlar onu oynatır.
    private let widePlayer = AVQueuePlayer()
    private var wideLooper: AVPlayerLooper?
    private var wideInUse = false
    private var windows: [DesktopWindow] = []
    private var systemAsleep = false
    private var screenLocked = false
    private var onBattery = WallpaperController.isOnBattery()
    private var powerSource: CFRunLoopSource?

    @Published private(set) var videoURL: URL?
    /// Seçili videonun ilk karesi (sekmede önizleme için).
    @Published private(set) var thumbnail: NSImage?
    @Published private(set) var isPlaying = false
    /// Oynatma kullanıcı dışında bir nedenle duruyorsa nedeni (ör. "Pilde").
    @Published private(set) var pauseReason: String?

    var userPaused: Bool {
        get { WallpaperSettings.userPaused }
        set { objectWillChange.send(); WallpaperSettings.userPaused = newValue; updatePlayback() }
    }

    /// Kapatmak duraklatmaktan farklıdır: pencereler ve video çözücü serbest bırakılır,
    /// seçili video ise yeniden açıldığında kaldığı yerden yüklenmek üzere hatırlanır.
    var isEnabled: Bool {
        get { WallpaperSettings.isEnabled }
        set {
            guard newValue != WallpaperSettings.isEnabled else { return }
            objectWillChange.send()
            WallpaperSettings.isEnabled = newValue
            if newValue, let url = videoURL { loadPlayers(url) } else { unloadPlayers() }
            rebuildWindows()
        }
    }

    var pauseOnBattery: Bool {
        get { WallpaperSettings.pauseOnBattery }
        set { objectWillChange.send(); WallpaperSettings.pauseOnBattery = newValue; updatePlayback() }
    }

    private override init() {
        WallpaperSettings.migrateFromLiveWallpaper()
        super.init()
        for p in [player, widePlayer] {
            p.isMuted = true
            p.preventsDisplaySleepDuringVideoPlayback = false
        }
        observeSystem()

        if let path = WallpaperSettings.videoPath, FileManager.default.fileExists(atPath: path) {
            setVideo(URL(fileURLWithPath: path))
        }
    }

    // MARK: - Video

    func setVideo(_ url: URL) {
        videoURL = url
        WallpaperSettings.videoPath = url.path
        loadThumbnail(for: url)
        if isEnabled { loadPlayers(url) } else { unloadPlayers() }
        rebuildWindows()
    }

    func clearVideo() {
        unloadPlayers()
        videoURL = nil
        thumbnail = nil
        WallpaperSettings.videoPath = nil
        rebuildWindows()
    }

    private func loadPlayers(_ url: URL) {
        unloadPlayers()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        if let wide = Self.ultrawideVariant(of: url) {
            wideLooper = AVPlayerLooper(player: widePlayer, templateItem: AVPlayerItem(url: wide))
        }
    }

    private func unloadPlayers() {
        player.pause()
        looper?.disableLooping()
        player.removeAllItems()
        looper = nil
        widePlayer.pause()
        wideLooper?.disableLooping()
        widePlayer.removeAllItems()
        wideLooper = nil
    }

    private func loadThumbnail(for url: URL) {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        generator.generateCGImageAsynchronously(for: .zero) { [weak self] image, _, _ in
            guard let image else { return }
            let size = NSSize(width: image.width, height: image.height)
            DispatchQueue.main.async { [weak self] in
                guard self?.videoURL == url else { return }
                self?.thumbnail = NSImage(cgImage: image, size: size)
            }
        }
    }

    // MARK: - Windows

    @objc private func rebuildWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
        if videoURL != nil, isEnabled {
            windows = NSScreen.screens.map { screen in
                let size = screen.frame.size
                let wide = wideLooper != nil && size.width / size.height > 2.0
                return DesktopWindow(screen: screen, player: wide ? widePlayer : player)
            }
            windows.forEach { $0.orderFront(nil) }
        }
        wideInUse = windows.contains { $0.player === widePlayer }
        updatePlayback()
    }

    private static func ultrawideVariant(of url: URL) -> URL? {
        let name = url.deletingPathExtension().lastPathComponent + "-ultrawide"
        let wide = url.deletingLastPathComponent().appendingPathComponent(name)
            .appendingPathExtension(url.pathExtension)
        return FileManager.default.fileExists(atPath: wide.path) ? wide : nil
    }

    // MARK: - Playback policy

    private func updatePlayback() {
        // Tam ekran bir uygulama ya da başka pencereler masaüstünü tamamen
        // kapattığında macOS pencereyi "görünmez" olarak bildirir.
        let visible = previewVisible || windows.contains { $0.occlusionState.contains(.visible) }
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let shouldPlay = videoURL != nil && isEnabled && !userPaused && !systemAsleep && !screenLocked && visible
            && !(pauseOnBattery && onBattery)
            && !lowPower
        let mainInUse = windows.contains { $0.player === player }
        for (p, inUse) in [(player, mainInUse), (widePlayer, wideInUse)] {
            if shouldPlay && inUse {
                if p.rate == 0 { p.play() }
            } else if p.rate != 0 {
                p.pause()
            }
        }
        // Görünürlük bildirimleri sık gelir; değişmeyen değeri yayınlayıp arayüzü boşuna yenileme.
        if isPlaying != shouldPlay { isPlaying = shouldPlay }
        let reason = videoURL == nil || userPaused || shouldPlay ? nil
            : !isEnabled ? L("Kapalı — macOS duvar kağıdı gösteriliyor", "Off — showing macOS wallpaper")
            : pauseOnBattery && onBattery ? L("Pilde duraklatıldı", "Paused on battery")
            : lowPower ? L("Düşük Güç Modunda duraklatıldı", "Paused in Low Power Mode")
            : !visible ? L("Masaüstü görünmüyor", "Desktop not visible")
            : L("Duraklatıldı", "Paused")
        if pauseReason != reason { pauseReason = reason }
    }

    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(systemWillSleep),
                              name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(systemWillSleep),
                              name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(systemDidWake),
                              name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(systemDidWake),
                              name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(stateChanged),
                              name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged),
                                               name: .appLanguageDidChange, object: nil)

        // Kilitlenme/kilit açılma yalnızca dağıtık bildirim olarak gelir.
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(screenDidLock),
                                name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        distributed.addObserver(self, selector: #selector(screenDidUnlock),
                                name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(rebuildWindows),
                           name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(stateChanged),
                           name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        center.addObserver(self, selector: #selector(powerChanged),
                           name: .powerSourceChanged, object: nil)
        center.addObserver(self, selector: #selector(lowPowerModeChanged),
                           name: .NSProcessInfoPowerStateDidChange, object: nil)

        // IOKit güç kaynağı değişikliklerini C geri çağrısıyla bildirir.
        if let source = IOPSNotificationCreateRunLoopSource({ _ in
            NotificationCenter.default.post(name: .powerSourceChanged, object: nil)
        }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = source
        }
    }

    @objc private func systemWillSleep() {
        systemAsleep = true
        updatePlayback()
    }

    @objc private func systemDidWake() {
        systemAsleep = false
        updatePlayback()
    }

    @objc private func screenDidLock() {
        screenLocked = true
        updatePlayback()
    }

    // Kilitten dönüşte AVPlayerLayer bazen siyah kalıyor; katmanları baştan kurmak bunu giderir.
    @objc private func screenDidUnlock() {
        screenLocked = false
        rebuildWindows()
    }

    @objc private func stateChanged() {
        updatePlayback()
    }

    @objc private func powerChanged() {
        onBattery = Self.isOnBattery()
        updatePlayback()
    }

    // Düşük Güç Modu bildirimi herhangi bir iş parçacığından gelebilir.
    @objc nonisolated private func lowPowerModeChanged() {
        DispatchQueue.main.async { [weak self] in self?.updatePlayback() }
    }

    private static func isOnBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return (type as String) == kIOPSBatteryPowerValue
    }
}
