import Foundation
import Testing
@testable import BarTouch

@MainActor
struct NotesStoreTests {
    func defaults() -> UserDefaults { UserDefaults(suiteName: "BarTouchTests-notes-\(UUID().uuidString)")! }

    @Test func startsWithOneEmptyNote() {
        let store = NotesStore(defaults: defaults())
        #expect(store.notes.count == 1)
        #expect(store.current.text.isEmpty)
    }

    @Test func importsTheOldSingleNote() {
        let d = defaults()
        d.set("eski not", forKey: "quickNotes")
        #expect(NotesStore(defaults: d).current.text == "eski not")
    }

    @Test func notesSurviveARestart() {
        let d = defaults()
        let store = NotesStore(defaults: d)
        store.update("bir")
        store.add()
        store.update("iki")
        let again = NotesStore(defaults: d)
        #expect(again.notes.map(\.text) == ["bir", "iki"])
    }

    @Test func deletingTheLastNoteLeavesAnEmptyOne() {
        let store = NotesStore(defaults: defaults())
        store.update("x")
        store.deleteCurrent()
        #expect(store.notes.count == 1)
        #expect(store.current.text.isEmpty)
    }

    @Test func exportsMarkdownWithTheFirstLineAsTitle() {
        #expect(NotesStore.markdown(for: "Alışveriş\nSüt\nEkmek") == "# Alışveriş\n\nSüt\nEkmek\n")
        #expect(NotesStore.markdown(for: "") == "")
    }
}
