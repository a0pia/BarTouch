import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Girişte başlatma ile elle açma çakışırsa ikinci kopya hemen kapanır.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id)
               .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            NSApp.terminate(nil)
            return
        }
        controller = NotchController()
        // Kayıtlı video varsa duvar kağıdı açılışta hemen başlasın.
        _ = WallpaperController.shared
    }
}
