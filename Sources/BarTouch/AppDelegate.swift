import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: NotchCoordinator?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Girişte başlatma ile elle açma çakışırsa ikinci kopya hemen kapanır.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id)
               .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            NSApp.terminate(nil)
            return
        }
        coordinator = NotchCoordinator()
        // Kayıtlı video varsa duvar kağıdı açılışta hemen başlasın.
        _ = WallpaperController.shared
    }
}
