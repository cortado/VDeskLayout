import Foundation

/// One document as found by a single reading. `placement == nil` means no window matched this time.
public struct ReadDocument: Hashable, Sendable {
    public var name: String
    public var fullName: String
    public var placement: DocumentPlacement?

    public init(name: String, fullName: String, placement: DocumentPlacement?) {
        self.name = name
        self.fullName = fullName
        self.placement = placement
    }
}

/// The remember/forget rules (spec §5.2). Pure: the caller reads Office, saves and notifies.
/// Every mutating method returns true when the file content changed (and should be saved).
public struct WindowMemory: Equatable, Sendable {
    public private(set) var file: WindowMemoryFile

    public init(file: WindowMemoryFile) { self.file = file }

    /// Apps with documents waiting to be restored or forgotten.
    public var pendingApps: [AppMemory] { file.apps.filter { !$0.pending.isEmpty } }

    /// Replaces the app's open list with what it has open now (the forget rule). A failed reading
    /// (`nil`) changes nothing. A document without a matched window keeps its last placement.
    public mutating func applyReading(bundleID: String, appName: String, documents: [ReadDocument]?, now: Date) -> Bool {
        guard let documents else { return false }
        var app = appMemory(bundleID: bundleID, appName: appName)
        // Last known placement: from the open list, else from what is waiting to be restored.
        let previous = Dictionary((app.pending + app.open).map { ($0.fullName, $0) }, uniquingKeysWith: { _, last in last })
        let newOpen = documents.map { read in
            RememberedDocument(bundleID: bundleID, name: read.name, fullName: read.fullName,
                               placement: read.placement ?? previous[read.fullName]?.placement, lastSeen: now)
        }
        let changed = !Self.sameContent(app.open, newOpen) || app.appName != appName
        app.open = newOpen
        app.appName = appName
        store(app)
        return changed
    }

    /// The app quit (the remember rule): its open documents join `pending`.
    public mutating func appTerminated(bundleID: String) -> Bool {
        guard var app = file.apps.first(where: { $0.bundleID == bundleID }), !app.open.isEmpty else { return false }
        var merged = Dictionary(app.pending.map { ($0.fullName, $0) }, uniquingKeysWith: { first, _ in first })
        for var doc in app.open {
            if let existing = merged[doc.fullName] {
                if existing.lastSeen > doc.lastSeen { continue }
                // A newer sighting without a window must not wipe the placement we had.
                doc.placement = doc.placement ?? existing.placement
            }
            merged[doc.fullName] = doc
        }
        app.pending = merged.values.sorted { $0.fullName < $1.fullName }
        app.open = []
        app.notified = false
        store(app)
        return true
    }

    /// At VDeskLayout start: an app with open documents quit while we were not watching if it is not running,
    /// or if it was started after its documents were last seen (e.g. after a Mac restart).
    /// `running` maps each running Office app to its launch date.
    public mutating func reconcileAtStartup(running: [String: Date]) -> Bool {
        var changed = false
        for app in file.apps where !app.open.isEmpty {
            let lastSeen = app.open.map(\.lastSeen).max() ?? .distantPast
            if let launched = running[app.bundleID], launched < lastSeen { continue }
            changed = appTerminated(bundleID: app.bundleID) || changed
        }
        return changed
    }

    public mutating func markNotified(bundleID: String) -> Bool {
        guard var app = file.apps.first(where: { $0.bundleID == bundleID }), !app.notified else { return false }
        app.notified = true
        store(app)
        return true
    }

    /// After restore or forget.
    public mutating func clearPending(bundleID: String) -> Bool {
        guard var app = file.apps.first(where: { $0.bundleID == bundleID }), !app.pending.isEmpty else { return false }
        app.pending = []
        app.notified = false
        store(app)
        return true
    }

    // MARK: - Helpers

    private func appMemory(bundleID: String, appName: String) -> AppMemory {
        file.apps.first { $0.bundleID == bundleID } ?? AppMemory(bundleID: bundleID, appName: appName)
    }

    private mutating func store(_ app: AppMemory) {
        if let index = file.apps.firstIndex(where: { $0.bundleID == app.bundleID }) {
            file.apps[index] = app
        } else {
            file.apps.append(app)
        }
    }

    /// Equal apart from `lastSeen`, so an unchanged reading does not rewrite the file every 30 s.
    private static func sameContent(_ a: [RememberedDocument], _ b: [RememberedDocument]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy {
            $0.name == $1.name && $0.fullName == $1.fullName && $0.placement == $1.placement
        }
    }
}
