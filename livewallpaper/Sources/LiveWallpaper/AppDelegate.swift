import AppKit
import ServiceManagement
import UniformTypeIdentifiers

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var controller: WallpaperController!

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // Dock simgesi yok, sadece menü çubuğu
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = WallpaperController()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "play.rectangle.on.rectangle",
                                           accessibilityDescription: "Live Wallpaper")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    // Menü her açılışta güncel durumdan yeniden kurulur.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if let url = controller.videoURL {
            let title = NSMenuItem(title: url.lastPathComponent, action: nil, keyEquivalent: "")
            title.isEnabled = false
            menu.addItem(title)
            menu.addItem(.separator())
        }

        menu.addItem(item("Video Seç…", #selector(chooseVideo), key: "o"))

        if controller.videoURL != nil {
            menu.addItem(item(controller.userPaused ? "Devam Et" : "Duraklat", #selector(togglePause), key: "p"))
            menu.addItem(item("Duvar Kağıdını Kaldır", #selector(clearVideo)))
        }

        menu.addItem(.separator())
        let battery = item("Pildeyken Duraklat", #selector(toggleBattery))
        battery.state = controller.pauseOnBattery ? .on : .off
        menu.addItem(battery)
        let login = item("Girişte Başlat", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(item("Çık", #selector(NSApplication.terminate(_:)), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = action == #selector(NSApplication.terminate(_:)) ? NSApp : self
        return item
    }

    // MARK: - Actions

    @objc private func chooseVideo() {
        let panel = NSOpenPanel()
        panel.title = "Duvar kağıdı için video seç"
        panel.allowedContentTypes = [.movie]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        controller.userPaused = false
        controller.setVideo(url)
    }

    @objc private func togglePause() {
        controller.userPaused.toggle()
    }

    @objc private func clearVideo() {
        controller.clearVideo()
    }

    @objc private func toggleBattery() {
        controller.pauseOnBattery.toggle()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Girişte başlatma ayarlanamadı"
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}
