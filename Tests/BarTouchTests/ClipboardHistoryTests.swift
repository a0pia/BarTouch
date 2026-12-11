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

@MainActor
struct ClipboardImageTests {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString)")
    var url: URL { dir.appendingPathComponent("clipboard.json") }

    func history() -> ClipboardHistory {
        ClipboardHistory(storeURL: url, pasteboard: NSPasteboard.withUniqueName(), watches: false)
    }

    func image(_ bytes: [UInt8] = [1, 2, 3]) -> ClipItem {
        ClipItem(id: UUID(), kind: .image, imageData: Data(bytes), date: .now)
    }

    func files() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("clips").path)) ?? []
    }

    @Test func imagesAreStoredAsSeparateFiles() throws {
        let h = history()
        h.insert(image())
        h.flushSave()
        #expect(files().count == 1)
        #expect(try !String(contentsOf: url, encoding: .utf8).contains("imageData"))
        #expect(history().items.first?.imageData == Data([1, 2, 3]))
    }

    @Test func removingAnItemDeletesItsFile() {
        let h = history()
        let item = h.insert(image())
        h.flushSave()
        h.remove(item)
        h.flushSave()
        #expect(files().isEmpty)
    }

    @Test func migratesInlineImagesFromTheOldFormat() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode([image([9, 9])]).write(to: url)
        let h = history()
        h.flushSave()
        #expect(h.items.first?.imageData == Data([9, 9]))
        #expect(files().count == 1)
    }

    @Test func downscalesLargeImages() throws {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2000, pixelsHigh: 1000, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let png = try #require(rep.representation(using: .png, properties: [:]))
        let small = try #require(ClipboardHistory.downscaledPNG(png, maxPixel: 800))
        let result = try #require(NSBitmapImageRep(data: small))
        #expect(result.pixelsWide == 800)
        #expect(result.pixelsHigh == 400)
    }
}

@MainActor
struct ClipboardFeatureTests {
    func history(_ board: NSPasteboard = NSPasteboard.withUniqueName()) -> ClipboardHistory {
        ClipboardHistory(storeURL: FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString)/c.json"),
                         pasteboard: board, watches: false)
    }

    @Test func searchMatchesTextAndFileNamesIgnoringCase() {
        let items = [ClipItem(id: UUID(), kind: .text, text: "Merhaba Dünya", date: .now),
                     ClipItem(id: UUID(), kind: .file, filePaths: ["/tmp/Rapor.pdf"], date: .now),
                     ClipItem(id: UUID(), kind: .image, imageData: Data([1]), date: .now)]
        #expect(ClipboardHistory.filter(items, query: "dünya").count == 1)
        #expect(ClipboardHistory.filter(items, query: "rapor").count == 1)
        #expect(ClipboardHistory.filter(items, query: "  ").count == 3)
        #expect(ClipboardHistory.filter(items, query: "yok").isEmpty)
    }

    @Test func keepsRichTextWhenCopyingBack() {
        let board = NSPasteboard.withUniqueName()
        let h = history(board)
        let rtf = Data("{\\rtf1 hi}".utf8)
        let item = h.insert(ClipItem(id: UUID(), kind: .text, text: "hi", rich: [NSPasteboard.PasteboardType.rtf.rawValue: rtf], date: .now))
        board.clearContents()
        h.copy(item)
        #expect(board.string(forType: .string) == "hi")
        #expect(board.data(forType: .rtf) == rtf)
    }

    @Test func readsRichTextFromThePasteboard() {
        let board = NSPasteboard.withUniqueName()
        board.clearContents()
        board.setString("hi", forType: .string)
        board.setData(Data("{\\rtf1 hi}".utf8), forType: .rtf)
        #expect(ClipboardHistory.richTypes(on: board)[NSPasteboard.PasteboardType.rtf.rawValue] != nil)
    }
}

@MainActor
struct TabCyclingTests {
    @Test func cyclesThroughVisibleTabsAndWraps() {
        let vm = NotchViewModel()
        let tabs = vm.visibleTabs
        vm.tab = tabs[0]
        vm.cycleTab(by: -1)
        #expect(vm.tab == tabs.last)
        vm.cycleTab(by: 1)
        #expect(vm.tab == tabs[0])
    }

    @Test func shortcutNumbersPickVisibleTabs() {
        let vm = NotchViewModel()
        vm.selectTab(number: 2)
        #expect(vm.tab == vm.visibleTabs[1])
        let before = vm.tab
        vm.selectTab(number: 99)
        #expect(vm.tab == before)
    }
}
