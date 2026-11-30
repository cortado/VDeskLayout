import Foundation

public enum StoreError: Error, Equatable {
    case corrupt
    case emptyName
    case duplicateName(String)
    case notFound
}

/// Reads and writes layouts.json. Every save first moves the existing file to layouts.json.bak
/// (even when it is corrupt), so a bad write or a hand edit never loses the previous version.
public final class LayoutStore {
    public let fileURL: URL
    public let backupURL: URL
    private let directory: URL
    /// Set when the last load found layouts.json unreadable and moved it aside to this file.
    public private(set) var recoveredCorruptFile: URL?

    public init(directory: URL) {
        self.directory = directory
        fileURL = directory.appendingPathComponent("layouts.json")
        backupURL = directory.appendingPathComponent("layouts.json.bak")
    }

    /// ~/Library/Application Support/VDeskLayout
    public static func defaultDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VDeskLayout", isDirectory: true)
    }

    // MARK: - Load / save

    /// Missing file → the backup if any, else empty. An unreadable file (main or backup) is moved
    /// aside to `<name>.corrupt-<time>` so later saves never overwrite it, and reported through
    /// `recoveredCorruptFile`. Never gets stuck: with nothing readable left it starts empty.
    public func load() throws -> LayoutFile {
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path) {
            if let file = try? decode(fileURL) { return file }
            recoveredCorruptFile = try setAside(fileURL)
        }
        if fm.fileExists(atPath: backupURL.path) {
            if let file = try? decode(backupURL) { return file }
            let aside = try setAside(backupURL)
            if recoveredCorruptFile == nil { recoveredCorruptFile = aside }
        }
        return LayoutFile()
    }

    public func save(_ file: LayoutFile) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if fm.fileExists(atPath: fileURL.path) {
            // Copy first, then swap in: the old backup is only replaced once the new copy exists.
            let temp = directory.appendingPathComponent("layouts.json.bak.tmp-\(UUID().uuidString)")
            try fm.copyItem(at: fileURL, to: temp)
            if fm.fileExists(atPath: backupURL.path) {
                _ = try fm.replaceItemAt(backupURL, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: backupURL)
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(file).write(to: fileURL, options: .atomic)
    }

    private func setAside(_ url: URL) throws -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let aside = directory.appendingPathComponent(
            "\(url.lastPathComponent).corrupt-\(formatter.string(from: Date()))-\(UUID().uuidString.prefix(4))")
        try FileManager.default.moveItem(at: url, to: aside)
        return aside
    }

    private func decode(_ url: URL) throws -> LayoutFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(LayoutFile.self, from: Data(contentsOf: url))
        } catch {
            throw StoreError.corrupt
        }
    }

    // MARK: - Operations (each loads, changes, saves and returns the new file)

    public func add(_ layout: Layout) throws -> LayoutFile {
        var file = try load()
        var layout = layout
        layout.name = try validName(layout.name, in: file, excluding: nil)
        file.layouts.append(layout)
        try save(file)
        return file
    }

    public func rename(id: UUID, to name: String) throws -> LayoutFile {
        var file = try load()
        let index = try indexOf(id, in: file)
        file.layouts[index].name = try validName(name, in: file, excluding: id)
        try save(file)
        return file
    }

    public func delete(id: UUID) throws -> LayoutFile {
        var file = try load()
        let index = try indexOf(id, in: file)
        file.layouts.remove(at: index)
        if file.lastAppliedID == id {
            file.lastAppliedID = nil
            file.lastAppliedDisplays = nil
        }
        try save(file)
        return file
    }

    /// Keeps the layout's id and name; takes the snapshot's date, display set and entries.
    public func replaceContents(id: UUID, with snapshot: Layout) throws -> LayoutFile {
        var file = try load()
        let index = try indexOf(id, in: file)
        file.layouts[index].savedAt = snapshot.savedAt
        file.layouts[index].displaySet = snapshot.displaySet
        file.layouts[index].entries = snapshot.entries
        try save(file)
        return file
    }

    public func markApplied(id: UUID, displays: DisplaySet) throws -> LayoutFile {
        var file = try load()
        _ = try indexOf(id, in: file)
        file.lastAppliedID = id
        file.lastAppliedDisplays = displays
        try save(file)
        return file
    }

    /// Drops the ✓ for good once the displays differ from when it was applied: macOS moves windows
    /// on display changes, so the layout is no longer in effect, even after switching back.
    public func clearAppliedIfDisplaysChanged(current: DisplaySet) throws -> LayoutFile {
        var file = try load()
        guard file.lastAppliedID != nil else { return file }
        if let applied = file.lastAppliedDisplays, applied.sameDisplays(as: current) { return file }
        file.lastAppliedID = nil
        file.lastAppliedDisplays = nil
        try save(file)
        return file
    }

    // MARK: - Helpers

    private func indexOf(_ id: UUID, in file: LayoutFile) throws -> Int {
        guard let index = file.layouts.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
        return index
    }

    private func validName(_ raw: String, in file: LayoutFile, excluding id: UUID?) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw StoreError.emptyName }
        let clash = file.layouts.contains {
            $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
        if clash { throw StoreError.duplicateName(name) }
        return name
    }
}
