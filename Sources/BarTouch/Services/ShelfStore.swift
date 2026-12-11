import AppKit
import UniformTypeIdentifiers

struct ShelfItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var path: String

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: path) }
}

/// Çentiğe bırakılan dosyaları geçici olarak tutar. Dosyalar kopyalanmaz; yalnızca yolları saklanır.
@MainActor
final class ShelfStore: ObservableObject {
    static let shared = ShelfStore()

    @Published private(set) var items: [ShelfItem] = []
    /// Son eklenenler (kısa süre vurgulanır).
    @Published private(set) var recentlyAdded: Set<UUID> = []
    /// Dosya sistemi bilgileri; kutucuklar her çizimde diske bakmasın diye burada tutulur.
    @Published private(set) var missing: Set<String> = []
    private(set) var directories: Set<String> = []

    private let key = "shelf.items"
    private var highlightEnd: DispatchWorkItem?

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([ShelfItem].self, from: data) {
            // Eski sürümler Finder'ın "/.file/id=…" referans yolunu saklıyordu; gerçek yola çevir.
            items = saved.map { item in
                var item = item
                if item.path.hasPrefix("/.file/id="), let url = URL(string: "file://" + item.path) {
                    item.path = Self.resolve(url).path
                }
                return item
            }
            .filter(\.exists)
        }
        refreshExistence()
    }

    /// Raf görünürken ve içerik değişince çağrılır.
    func refreshExistence() {
        var gone: Set<String> = [], folders: Set<String> = []
        for item in items {
            var isDirectory: ObjCBool = false
            if !FileManager.default.fileExists(atPath: item.path, isDirectory: &isDirectory) {
                gone.insert(item.path)
            } else if isDirectory.boolValue {
                folders.insert(item.path)
            }
        }
        directories = folders
        if gone != missing { missing = gone }
    }

    func add(_ urls: [URL]) {
        var added: [ShelfItem] = []
        for url in urls where url.isFileURL {
            let path = Self.resolve(url).standardizedFileURL.path
            guard !items.contains(where: { $0.path == path }) else { continue }
            added.append(ShelfItem(path: path))
        }
        guard !added.isEmpty else { return }
        items.append(contentsOf: added)
        recentlyAdded = Set(added.map(\.id))
        refreshExistence()
        save()
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        // Art arda eklemede önceki bekleme yeni vurguyu erken kaldırmasın.
        highlightEnd?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.recentlyAdded = [] }
        highlightEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    /// SwiftUI `onDrop` sağlayıcılarından dosya yollarını alır.
    func add(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }
        for provider in fileProviders {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { ShelfStore.shared.add([url]) } }
            }
        }
        return true
    }

    /// Finder sürüklemeleri çoğu zaman "file:///.file/id=…" biçiminde dosya referansı verir. Bu yolla ad
    /// "id=…" görünür, simge de dosya türünü bilemez; referans gerçek dosya yoluna çevrilir.
    nonisolated static func resolve(_ url: URL) -> URL {
        (url as NSURL).filePathURL ?? url
    }

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        items.removeAll()
        save()
    }

    func open(_ item: ShelfItem) { NSWorkspace.shared.open(item.url) }

    func reveal(_ items: [ShelfItem]) {
        NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url))
    }

    func airDrop(_ items: [ShelfItem]) {
        let urls = items.filter(\.exists).map(\.url)
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: key) }
    }
}
