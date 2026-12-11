import Foundation

/// Reads and writes window-memory.json, keeping the previous version in window-memory.json.bak
/// (same pattern as `LayoutStore`). Never throws on load: the memory is a convenience, so an
/// unreadable file falls back to the backup and then to empty.
public final class WindowMemoryStore {
    public let fileURL: URL
    public let backupURL: URL
    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
        fileURL = directory.appendingPathComponent("window-memory.json")
        backupURL = directory.appendingPathComponent("window-memory.json.bak")
    }

    public func load() -> WindowMemoryFile {
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path) {
            if let file = decode(fileURL) { return file }
            setAside(fileURL)
        }
        if fm.fileExists(atPath: backupURL.path), let file = decode(backupURL) { return file }
        return WindowMemoryFile()
    }

    public func save(_ file: WindowMemoryFile) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if fm.fileExists(atPath: fileURL.path) {
            let temp = directory.appendingPathComponent("window-memory.json.bak.tmp-\(UUID().uuidString)")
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

    /// Removes the file, its backup and any set-aside corrupt copies (they hold document addresses too).
    public func delete() throws {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasPrefix("window-memory.json") {
            try fm.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private func decode(_ url: URL) -> WindowMemoryFile? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WindowMemoryFile.self, from: Data(contentsOf: url))
    }

    private func setAside(_ url: URL) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let aside = directory.appendingPathComponent("\(url.lastPathComponent).corrupt-\(formatter.string(from: Date()))")
        try? FileManager.default.moveItem(at: url, to: aside)
    }
}
