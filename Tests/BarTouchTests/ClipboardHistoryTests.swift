import AppKit
import Testing
@testable import BarTouch

@MainActor
struct ClipboardHistoryTests {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString)/clipboard.json")

    func history() -> ClipboardHistory {
        ClipboardHistory(storeURL: url, pasteboard: NSPasteboard.withUniqueName(), watches: false)
    }

    func text(_ s: String) -> ClipItem { ClipItem(id: UUID(), kind: .text, text: s, date: .now) }

    @Test func secretItemsNeverReachDisk() throws {
        let h = history()
        h.insert(text("herkese acik"))
        h.toggleSecret(h.insert(text("parola-123")))
        h.flushSave()
        let saved = try String(contentsOf: url, encoding: .utf8)
        #expect(saved.contains("herkese acik"))
        #expect(!saved.contains("parola-123"))
        #expect(h.items.count == 2)
    }

    @Test func historyFileIsPrivate() throws {
        let h = history()
        h.insert(text("a"))
        h.flushSave()
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func turningSavingOffDeletesTheFile() {
        let h = history()
        h.insert(text("a"))
        h.flushSave()
        h.savesToDisk = false
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(h.items.count == 1)
    }

    @Test func skipsPausedConcealedAndExcludedSources() {
        let excluded: Set<String> = ["com.apple.Passwords"]
        func record(_ types: Set<String> = [], from app: String? = "com.apple.TextEdit", paused: Bool = false) -> Bool {
            ClipboardHistory.shouldRecord(types: types, source: app, paused: paused, excluded: excluded)
        }
        #expect(record())
        #expect(record(from: nil))
        #expect(!record(paused: true))
        #expect(!record(["org.nspasteboard.ConcealedType"]))
        #expect(!record(from: "com.apple.Passwords"))
    }

    @Test func repeatedContentMovesToFrontWithoutDuplicating() {
        let h = history()
        h.insert(text("a")); h.insert(text("b")); h.insert(text("a"))
        #expect(h.items.map(\.text) == ["a", "b"])
    }

    @Test func trimKeepsPinnedItemsWithinTheLimit() {
        let h = history()
        h.togglePin(h.insert(text("pinned")))
        for i in 0..<50 { h.insert(text("\(i)")) }
        #expect(h.items.count == 40)
        #expect(h.items.contains { $0.text == "pinned" })
    }
}
