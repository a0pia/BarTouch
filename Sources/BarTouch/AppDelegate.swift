import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = NotchController()
        // Kayıtlı video varsa duvar kağıdı açılışta hemen başlasın.
        _ = WallpaperController.shared
    }
}
