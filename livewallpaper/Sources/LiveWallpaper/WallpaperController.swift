import AppKit
import AVFoundation
import IOKit.ps

extension Notification.Name {
    static let powerSourceChanged = Notification.Name("LiveWallpaper.powerSourceChanged")
}

/// Tek bir video oynatıcıyı tüm ekranlardaki masaüstü pencerelerine bağlar ve
/// oynatmanın ne zaman duraklatılacağına karar verir.
@MainActor
final class WallpaperController: NSObject {
    // Tek oynatıcı, birden çok AVPlayerLayer: video bir kez çözülür, her ekranda gösterilir.
    private let player = AVQueuePlayer()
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

    private(set) var videoURL: URL?

    var isPlaying: Bool { player.rate != 0 || widePlayer.rate != 0 }

    var userPaused: Bool {
        get { Settings.userPaused }
        set { Settings.userPaused = newValue; updatePlayback() }
    }

    var pauseOnBattery: Bool {
        get { Settings.pauseOnBattery }
        set { Settings.pauseOnBattery = newValue; updatePlayback() }
    }

    override init() {
        super.init()
        for p in [player, widePlayer] {
            p.isMuted = true
            p.preventsDisplaySleepDuringVideoPlayback = false
        }
        observeSystem()

        if let path = Settings.videoPath, FileManager.default.fileExists(atPath: path) {
            setVideo(URL(fileURLWithPath: path))
        }
    }

    // MARK: - Video

    func setVideo(_ url: URL) {
        looper?.disableLooping()
        player.removeAllItems()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        wideLooper?.disableLooping()
        widePlayer.removeAllItems()
        wideLooper = nil
        if let wide = Self.ultrawideVariant(of: url) {
            wideLooper = AVPlayerLooper(player: widePlayer, templateItem: AVPlayerItem(url: wide))
        }
        videoURL = url
        Settings.videoPath = url.path
        rebuildWindows()
    }

    func clearVideo() {
        player.pause()
        looper?.disableLooping()
        player.removeAllItems()
        looper = nil
        widePlayer.pause()
        wideLooper?.disableLooping()
        widePlayer.removeAllItems()
        wideLooper = nil
        videoURL = nil
        Settings.videoPath = nil
        rebuildWindows()
    }

    // MARK: - Windows

    @objc private func rebuildWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
        if videoURL != nil {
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
        let visible = windows.contains { $0.occlusionState.contains(.visible) }
        let shouldPlay = videoURL != nil && !userPaused && !systemAsleep && !screenLocked && visible
            && !(pauseOnBattery && onBattery)
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let mainInUse = windows.contains { $0.player === player }
        for (p, inUse) in [(player, mainInUse), (widePlayer, wideInUse)] {
            if shouldPlay && inUse {
                if p.rate == 0 { p.play() }
            } else if p.rate != 0 {
                p.pause()
            }
        }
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
