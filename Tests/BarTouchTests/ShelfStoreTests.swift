import Foundation
import Testing
@testable import BarTouch

@MainActor
struct ShelfStoreTests {
    let dir: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.resolvingSymlinksInPath()
    }()
    var storeURL: URL { dir.appendingPathComponent("shelf.json") }

    @Test func followsARenamedFileAfterRestart() throws {
        let file = dir.appendingPathComponent("a.txt")
        try Data("x".utf8).write(to: file)
        ShelfStore(storeURL: storeURL).add([file])
        let renamed = dir.appendingPathComponent("b.txt")
        try FileManager.default.moveItem(at: file, to: renamed)
        #expect(ShelfStore(storeURL: storeURL).items.map(\.name) == ["b.txt"])
    }

    @Test func dropsDeletedFiles() throws {
        let file = dir.appendingPathComponent("a.txt")
        try Data("x".utf8).write(to: file)
        ShelfStore(storeURL: storeURL).add([file])
        try FileManager.default.removeItem(at: file)
        #expect(ShelfStore(storeURL: storeURL).items.isEmpty)
    }
}
