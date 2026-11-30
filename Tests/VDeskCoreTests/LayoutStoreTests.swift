import Foundation
import Testing
@testable import VDeskCore

@Suite struct LayoutStoreTests {
    let dir: URL = FileManager.default.temporaryDirectory
        .appendingPathComponent("LayoutStoreTests-\(UUID().uuidString)", isDirectory: true)
    var fileURL: URL { dir.appendingPathComponent("layouts.json") }
    var backupURL: URL { dir.appendingPathComponent("layouts.json.bak") }

    func layout(_ name: String) -> Layout {
        Layout(
            name: name,
            savedAt: Date(timeIntervalSince1970: 1_800_000_000),
            displaySet: DisplaySet([DisplayInfo(uuid: "D1", name: "LS49C95xU")]),
            entries: [LayoutEntry(bundleID: "com.apple.finder", appName: "Finder",
                                  desktop: DesktopRef(displayUUID: "D1", indexOnDisplay: 2, globalNumber: 2))])
    }

    func writeGarbage(to url: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{garbage".utf8).write(to: url)
    }

    @Test func roundTrip() throws {
        let store = LayoutStore(directory: dir)
        _ = try store.add(layout("Pult"))
        let written = try store.add(layout("Møterom"))
        #expect(try LayoutStore(directory: dir).load() == written)
        #expect(written.layouts.map(\.name) == ["Pult", "Møterom"])
    }

    @Test func missingFileGivesEmpty() throws {
        let file = try LayoutStore(directory: dir).load()
        #expect(file.layouts.isEmpty)
        #expect(file.schemaVersion == 1)
    }

    @Test func loadFallsBackToBackup() throws {
        let store = LayoutStore(directory: dir)
        let v1 = LayoutFile(layouts: [layout("v1")])
        try store.save(v1)
        try store.save(LayoutFile(layouts: [layout("v2")]))  // .bak is now v1
        try Data("{garbage".utf8).write(to: fileURL)
        #expect(try store.load() == v1)
    }

    @Test func saveKeepsCorruptFileAsBackup() throws {
        try writeGarbage(to: fileURL)
        let store = LayoutStore(directory: dir)
        let x = LayoutFile(layouts: [layout("x")])
        try store.save(x)
        #expect(try String(contentsOf: backupURL, encoding: .utf8) == "{garbage")
        #expect(try store.load() == x)
    }

    @Test func corruptFileIsSetAsideAndReported() throws {
        let store = LayoutStore(directory: dir)
        let v1 = LayoutFile(layouts: [layout("v1")])
        try store.save(v1)
        try store.save(LayoutFile(layouts: [layout("v2")]))
        try Data("{hand edit".utf8).write(to: fileURL)
        #expect(try store.load() == v1)
        let aside = try #require(store.recoveredCorruptFile)
        #expect(try String(contentsOf: aside, encoding: .utf8) == "{hand edit")
        // Two more saves must not lose the hand-edited copy.
        _ = try store.add(layout("x"))
        _ = try store.add(layout("y"))
        #expect(try String(contentsOf: aside, encoding: .utf8) == "{hand edit")
    }

    @Test func bothCorruptSetsBothAsideAndGivesEmpty() throws {
        try writeGarbage(to: fileURL)
        try writeGarbage(to: backupURL)
        let store = LayoutStore(directory: dir)
        #expect(try store.load().layouts.isEmpty)
        #expect(store.recoveredCorruptFile != nil)
        let aside = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains(".corrupt-") }
        #expect(aside.count == 2)
        // Not stuck: saving and loading work again.
        _ = try store.add(layout("ny"))
        #expect(try LayoutStore(directory: dir).load().layouts.map(\.name) == ["ny"])
    }

    @Test func corruptBackupWithoutMainIsSetAside() throws {
        try writeGarbage(to: backupURL)
        let store = LayoutStore(directory: dir)
        #expect(try store.load().layouts.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: backupURL.path))
        #expect(store.recoveredCorruptFile != nil)
    }

    @Test func rejectsEmptyAndDuplicateNames() throws {
        let store = LayoutStore(directory: dir)
        #expect(throws: StoreError.emptyName) { try store.add(layout("  ")) }
        _ = try store.add(layout("Pult"))
        #expect(throws: StoreError.duplicateName("pult")) { try store.add(layout("pult ")) }
    }

    @Test func addTrimsName() throws {
        let file = try LayoutStore(directory: dir).add(layout("  Pult  "))
        #expect(file.layouts.first?.name == "Pult")
    }

    @Test func renameDeleteReplaceMarkApplied() throws {
        let store = LayoutStore(directory: dir)
        let a = layout("A"), b = layout("B")
        _ = try store.add(a)
        _ = try store.add(b)

        var file = try store.rename(id: a.id, to: "A2")
        #expect(file.layouts.map(\.name) == ["A2", "B"])
        #expect(throws: StoreError.duplicateName("B")) { try store.rename(id: a.id, to: "B") }

        var snapshot = layout("ignored")
        snapshot.savedAt = Date(timeIntervalSince1970: 1_900_000_000)
        snapshot.entries = []
        file = try store.replaceContents(id: b.id, with: snapshot)
        let replaced = try #require(file.layouts.first { $0.id == b.id })
        #expect(replaced.name == "B")
        #expect(replaced.entries.isEmpty)
        #expect(replaced.savedAt == snapshot.savedAt)

        file = try store.markApplied(id: b.id, displays: desk)
        #expect(file.lastAppliedID == b.id)
        #expect(file.lastAppliedDisplays == desk)

        file = try store.delete(id: b.id)
        #expect(file.layouts.map(\.id) == [a.id])
        #expect(file.lastAppliedID == nil)

        let unknown = UUID()
        #expect(throws: StoreError.notFound) { try store.delete(id: unknown) }
        #expect(throws: StoreError.notFound) { try store.rename(id: unknown, to: "x") }
        #expect(throws: StoreError.notFound) { try store.markApplied(id: unknown, displays: desk) }
    }

    let desk = DisplaySet([DisplayInfo(uuid: "D1", name: "LS49C95xU")])
    let laptop = DisplaySet([DisplayInfo(uuid: "B1", name: "Built-in")])

    @Test func appliedMarkSurvivesSameDisplays() throws {
        let store = LayoutStore(directory: dir)
        let a = try #require(try store.add(layout("A")).layouts.first)
        _ = try store.markApplied(id: a.id, displays: desk)
        let file = try store.clearAppliedIfDisplaysChanged(current: DisplaySet([DisplayInfo(uuid: "d1", name: "x")]))
        #expect(file.lastAppliedID == a.id)
    }

    @Test func appliedMarkIsClearedForGoodWhenDisplaysChange() throws {
        let store = LayoutStore(directory: dir)
        let a = try #require(try store.add(layout("A")).layouts.first)
        _ = try store.markApplied(id: a.id, displays: desk)
        #expect(try store.clearAppliedIfDisplaysChanged(current: laptop).lastAppliedID == nil)
        // Back on the desk the mark stays gone: macOS may have moved windows in between.
        #expect(try store.clearAppliedIfDisplaysChanged(current: desk).lastAppliedID == nil)
        #expect(try store.load().lastAppliedDisplays == nil)
    }

    @Test func legacyMarkWithoutDisplaysIsCleared() throws {
        let store = LayoutStore(directory: dir)
        let a = try #require(try store.add(layout("A")).layouts.first)
        var legacy = try store.load()
        legacy.lastAppliedID = a.id
        try FileManager.default.removeItem(at: fileURL)
        try JSONEncoder().encode(legacy).write(to: fileURL)
        #expect(try store.clearAppliedIfDisplaysChanged(current: desk).lastAppliedID == nil)
    }
}
