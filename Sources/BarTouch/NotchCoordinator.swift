import AppKit
import Combine

/// Ekran ayarına göre bir ya da birkaç `NotchController` yönetir ve paylaşılan servisleri (pano, zamanlayıcı,
/// takvim, ses göstergesi, genel kısayollar) yalnızca bir kez bağlayıp tüm panellere dağıtır.
@MainActor
final class NotchCoordinator {
    private var controllers: [NotchController] = []
    private var subscriptions: Set<AnyCancellable> = []

    /// Hangi ekranlara panel kurulacağı; nil, "çentikli ya da ana ekran" demektir.
    nonisolated static func targets(mode: AppSettings.ScreenMode, displays: [UInt32]) -> [UInt32?] {
        mode == .allDisplays && !displays.isEmpty ? displays.map { Optional($0) } : [nil]
    }

    init() {
        rebuild()
        connectServices()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        AppSettings.shared.$screenMode.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuild() }.store(in: &subscriptions)
    }

    private func rebuild() {
        let displays = NSScreen.screens.compactMap {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        }
        let wanted = Self.targets(mode: AppSettings.shared.screenMode, displays: displays)
        // Zaten doğru olanlar korunur; fazlalar kaldırılır, eksikler kurulur.
        let stale = controllers.filter { !wanted.contains($0.displayID) }
        stale.forEach { $0.teardown() }
        controllers.removeAll { c in stale.contains { $0 === c } }
        for id in wanted where !controllers.contains(where: { $0.displayID == id }) {
            controllers.append(NotchController(displayID: id))
        }
        controllers.forEach { $0.refreshScreen() }
    }

    private func broadcast(_ peek: Peek) { controllers.forEach { $0.show(peek) } }

    private func connectServices() {
        ClipboardHistory.shared.onNewItem = { [weak self] item in self?.broadcast(.clip(item)) }
        LevelMonitor.shared.onChange = { [weak self] reading in self?.broadcast(.level(reading)) }
        LevelMonitor.shared.start()
        TimerController.shared.onFinish = { [weak self] notice in self?.broadcast(.timer(notice)) }

        let calendar = CalendarService.shared
        calendar.onAlert = { [weak self] alert in
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            NSSound(named: "Tink")?.play()
            self?.broadcast(.calendar(alert))
        }
        calendar.start()

        // Kısayol, farenin bulunduğu ekrandaki panele gider.
        GlobalHotKeys.shared.onAction = { [weak self] action in
            guard let self else { return }
            let mouse = NSEvent.mouseLocation
            let target = self.controllers.first { $0.screenFrame.contains(mouse) } ?? self.controllers.first
            target?.handleHotKey(action)
        }
        if AppSettings.shared.globalShortcuts { GlobalHotKeys.shared.register() }
    }
}
