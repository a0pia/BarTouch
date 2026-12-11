import AppKit

/// Günde en fazla bir kez GitHub Releases'teki son etiketi okur; yeni sürüm varsa ayarlarda gösterilir.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    private static let latest = URL(string: "https://api.github.com/repos/a0pia/BarTouch/releases/latest")!
    private static let page = URL(string: "https://github.com/a0pia/BarTouch/releases/latest")!

    @Published private(set) var newVersion: String?

    private var checkedAt = Date.distantPast

    private struct Release: Decodable { let tag_name: String }

    nonisolated static func isNewer(_ tag: String, than current: String) -> Bool {
        let trimmed = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let parts = trimmed.split(separator: ".").map { Int($0) }
        guard !parts.isEmpty, !parts.contains(nil) else { return false }
        var new = parts.compactMap { $0 }
        var old = current.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(new.count, old.count)
        new += Array(repeating: 0, count: count - new.count)
        old += Array(repeating: 0, count: count - old.count)
        return old.lexicographicallyPrecedes(new)
    }

    func checkIfDue() {
        guard AppSettings.shared.checksForUpdates,
              let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return }
        guard Date().timeIntervalSince(checkedAt) > 86_400 else { return }
        checkedAt = Date()
        Task {
            // Yayın yoksa (404) ya da bağlantı yoksa sessizce geçilir.
            guard let (data, _) = try? await URLSession.shared.data(from: Self.latest),
                  let release = try? JSONDecoder().decode(Release.self, from: data) else { return }
            newVersion = Self.isNewer(release.tag_name, than: current) ? release.tag_name : nil
        }
    }

    func openReleasePage() { NSWorkspace.shared.open(Self.page) }
}
