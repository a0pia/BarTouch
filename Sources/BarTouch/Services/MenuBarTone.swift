import AppKit

/// Menü çubuğunun yazıları açık mı koyu mu; şeffaf şarkı şeridinin yazı rengi buna uyar.
/// macOS bu kararı duvar kağıdına göre verir; görünmez (sıfır genişlikli) bir menü öğesinin
/// görünümünü izleyerek aynı kararı okuruz. Ekran kaydı izni gerekmez.
@MainActor
final class MenuBarTone: ObservableObject {
    static let shared = MenuBarTone()

    @Published private(set) var isLight = false
    private let probe = NSStatusBar.system.statusItem(withLength: 0)
    private var observation: NSKeyValueObservation?

    private init() {
        guard let button = probe.button else { return }
        observation = button.observe(\.effectiveAppearance, options: [.initial, .new]) { button, _ in
            // AppKit görünüm değişikliklerini ana iş parçacığında bildirir.
            let light = MainActor.assumeIsolated {
                button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
            }
            DispatchQueue.main.async {
                MenuBarTone.shared.isLight = light == .aqua || light == .vibrantLight
            }
        }
    }
}
