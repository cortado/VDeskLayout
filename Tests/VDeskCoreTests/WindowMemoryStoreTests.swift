import Foundation
import Testing
@testable import VDeskCore

@Suite struct WindowMemoryStoreTests {
    let dir: URL = FileManager.default.temporaryDirectory
        .appendingPathComponent("WindowMemoryStoreTests-\(UUID().uuidString)", isDirectory: true)

    func sample(_ name: String) -> WindowMemoryFile {
        WindowMemoryFile(apps: [AppMemory(bundleID: "com.microsoft.Excel", appName: "Excel", open: [
            RememberedDocument(bundleID: "com.microsoft.Excel", name: name, fullName: "https://x/\(name)",
                               placement: nil, lastSeen: Date(timeIntervalSince1970: 1_800_000_000)),
        ])])
    }

    @Test func roundTrips() throws {
        let store = WindowMemoryStore(directory: dir)
        try store.save(sample("A.xlsx"))
        #expect(WindowMemoryStore(directory: dir).load() == sample("A.xlsx"))
    }

    @Test func missingFileLoadsEmpty() {
        #expect(WindowMemoryStore(directory: dir).load() == WindowMemoryFile())
    }

    @Test func loadFallsBackToBackup() throws {
        let store = WindowMemoryStore(directory: dir)
        try store.save(sample("A.xlsx"))
        try store.save(sample("B.xlsx"))
        try Data("{garbage".utf8).write(to: store.fileURL)
        #expect(store.load() == sample("A.xlsx"))
    }

    @Test func deleteRemovesFileAndBackup() throws {
        let store = WindowMemoryStore(directory: dir)
        try store.save(sample("A.xlsx"))
        try store.save(sample("B.xlsx"))
        try store.delete()
        let fm = FileManager.default
        #expect(!fm.fileExists(atPath: store.fileURL.path))
        #expect(!fm.fileExists(atPath: store.backupURL.path))
    }

    @Test func deleteWithoutFilesDoesNotThrow() throws {
        try WindowMemoryStore(directory: dir).delete()
    }
}
