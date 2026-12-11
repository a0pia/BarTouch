import AppKit

struct QuickNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var text = ""
    var date = Date()
}

/// Hızlı notlar: birden çok not, hepsi UserDefaults'ta saklanır.
@MainActor
final class NotesStore: ObservableObject {
    static let shared = NotesStore()

    @Published private(set) var notes: [QuickNote]
    @Published private(set) var index = 0

    private let defaults: UserDefaults
    private static let key = "quickNotes.list"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([QuickNote].self, from: data), !saved.isEmpty {
            notes = saved
        } else {
            // Eski sürümün tek notu.
            notes = [QuickNote(text: defaults.string(forKey: "quickNotes") ?? "")]
        }
    }

    var current: QuickNote { notes[index] }

    func update(_ text: String) {
        notes[index].text = text
        notes[index].date = Date()
        save()
    }

    func add() {
        // Boş not varken yenisini açmak yerine ona geç.
        if let empty = notes.firstIndex(where: { $0.text.isEmpty }) { index = empty; return }
        notes.append(QuickNote())
        index = notes.count - 1
        save()
    }

    func select(offset: Int) {
        index = (index + offset + notes.count) % notes.count
    }

    func deleteCurrent() {
        notes.remove(at: index)
        if notes.isEmpty { notes = [QuickNote()] }
        index = min(index, notes.count - 1)
        save()
    }

    /// İlk satır başlık olur.
    nonisolated static func markdown(for text: String) -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let body = lines.dropFirst().joined(separator: "\n")
        return "# \(lines[0])\n\n\(body)\n".replacingOccurrences(of: "\n\n\n", with: "\n\n")
    }

    func exportCurrent() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        let title = current.text.split(separator: "\n").first.map(String.init) ?? L("Not", "Note")
        panel.nameFieldStringValue = String(title.prefix(40)) + ".md"
        let text = Self.markdown(for: current.text)
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(notes) { defaults.set(data, forKey: Self.key) }
    }
}
