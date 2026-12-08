import AppKit
import UniformTypeIdentifiers

struct AppEntry: Identifiable, Equatable {
    let url: URL
    var id: String { url.path }
    var name: String { FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "") }
    /// Simge önbellekten gelir; her çizimde Finder'dan yeniden istenmez.
    @MainActor var icon: NSImage { ImageCache.icon(forPath: url.path) }
}

/// Çentikten tek tıkla açılan uygulama kısayollarını yönetir.
@MainActor
final class AppLauncher: ObservableObject {
    static let shared = AppLauncher()

    @Published private(set) var pinned: [AppEntry] = []
    /// Kısayol olarak eklenebilecek, şu an açık olan uygulamalar.
    @Published private(set) var running: [AppEntry] = []
    @Published private(set) var runningPaths: Set<String> = []
    @Published var isAdding = false
    @Published var isEditing = false

    private let defaultsKey = "launcherApps"
    private static let screenshotApp = "/System/Applications/Utilities/Screenshot.app"

    private init() {
        let paths = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? [Self.screenshotApp]
        pinned = paths
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { AppEntry(url: URL(fileURLWithPath: $0)) }
        refreshRunning()
    }

    func refreshRunning() {
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap(\.bundleURL)
        runningPaths = Set(apps.map(\.path))
        let pinnedPaths = Set(pinned.map(\.id))
        running = apps
            .filter { !pinnedPaths.contains($0.path) }
            .map { AppEntry(url: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func launch(_ app: AppEntry) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: config)
    }

    func add(_ url: URL) {
        guard !pinned.contains(where: { $0.url.path == url.path }) else { return }
        pinned.append(AppEntry(url: url))
        save()
        refreshRunning()
    }

    func remove(_ app: AppEntry) {
        pinned.removeAll { $0 == app }
        if pinned.isEmpty { isEditing = false }
        save()
        refreshRunning()
    }

    func move(_ app: AppEntry, by offset: Int) {
        guard let i = pinned.firstIndex(of: app) else { return }
        let j = max(0, min(pinned.count - 1, i + offset))
        pinned.swapAt(i, j)
        save()
    }

    /// Açık olmayan bir uygulamayı Finder penceresinden seçtirir.
    func chooseOther() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = L("Kısayol ekle", "Add Shortcut")
        panel.message = L("Çentikten hızlıca açmak istediğiniz uygulamaları seçin", "Choose apps to open quickly from the notch")
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            MainActor.assumeIsolated {
                guard response == .OK else { return }
                panel.urls.forEach { self?.add($0) }
                self?.isAdding = false
            }
        }
    }

    private func save() {
        UserDefaults.standard.set(pinned.map(\.id), forKey: defaultsKey)
    }
}
