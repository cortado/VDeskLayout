import CoreGraphics
import Foundation

/// One active display, identified by its CoreGraphics display UUID.
public struct DisplayInfo: Codable, Hashable, Sendable {
    public var uuid: String
    public var name: String

    public init(uuid: String, name: String) {
        self.uuid = uuid
        self.name = name
    }
}

/// The set of active displays a layout was saved on.
public struct DisplaySet: Codable, Hashable, Sendable {
    /// Sorted by uuid (case-insensitive) so equal sets encode identically.
    public var displays: [DisplayInfo]

    public init(_ displays: [DisplayInfo]) {
        self.displays = displays.sorted { $0.uuid.lowercased() < $1.uuid.lowercased() }
    }

    /// True when both sets contain the same display UUIDs, ignoring order and case.
    public func sameDisplays(as other: DisplaySet) -> Bool {
        Set(displays.map { $0.uuid.lowercased() }) == Set(other.displays.map { $0.uuid.lowercased() })
    }

    /// Human-readable name, e.g. "Built-in Retina Display + LS49C95xU".
    public var title: String { displays.map(\.name).joined(separator: " + ") }
}

/// A desktop as stored in a layout: never an internal Space ID, which does not survive display changes.
public struct DesktopRef: Codable, Hashable, Sendable {
    public var displayUUID: String
    /// 1-based position among the normal desktops on that display.
    public var indexOnDisplay: Int
    /// 1-based Mission Control "Desktop N", counted across all displays.
    public var globalNumber: Int

    public init(displayUUID: String, indexOnDisplay: Int, globalNumber: Int) {
        self.displayUUID = displayUUID
        self.indexOnDisplay = indexOnDisplay
        self.globalNumber = globalNumber
    }
}

/// Where one window was. Window IDs last until the app (or the Mac) restarts.
public struct WindowPlacement: Codable, Hashable, Sendable {
    public var windowID: UInt32
    public var desktop: DesktopRef
    /// Position and size when saved. Missing in layouts saved before 2.0.
    public var frame: Frame?

    public init(windowID: UInt32, desktop: DesktopRef, frame: Frame? = nil) {
        self.windowID = windowID
        self.desktop = desktop
        self.frame = frame
    }
}

public struct LayoutEntry: Codable, Hashable, Sendable {
    public var bundleID: String
    public var appName: String
    /// The app's main desktop: where its front window was, and where unknown windows go.
    public var desktop: DesktopRef
    /// Each known window's own desktop.
    public var windows: [WindowPlacement]

    public init(bundleID: String, appName: String, desktop: DesktopRef, windows: [WindowPlacement] = []) {
        self.bundleID = bundleID
        self.appName = appName
        self.desktop = desktop
        self.windows = windows
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try c.decode(String.self, forKey: .bundleID)
        appName = try c.decode(String.self, forKey: .appName)
        desktop = try c.decode(DesktopRef.self, forKey: .desktop)
        windows = try c.decodeIfPresent([WindowPlacement].self, forKey: .windows) ?? []
    }
}

public struct Layout: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var savedAt: Date
    public var displaySet: DisplaySet
    public var entries: [LayoutEntry]

    public init(id: UUID = UUID(), name: String, savedAt: Date, displaySet: DisplaySet, entries: [LayoutEntry]) {
        self.id = id
        self.name = name
        self.savedAt = savedAt
        self.displaySet = displaySet
        self.entries = entries
    }
}

/// The whole contents of layouts.json.
public struct LayoutFile: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var layouts: [Layout] = []
    /// The layout shown with ✓: applied on the current displays, with no display change since.
    public var lastAppliedID: UUID?
    /// The displays connected when `lastAppliedID` was applied. Missing in files from before 0.1.1.
    public var lastAppliedDisplays: DisplaySet?

    public init(schemaVersion: Int = 1, layouts: [Layout] = [], lastAppliedID: UUID? = nil,
                lastAppliedDisplays: DisplaySet? = nil) {
        self.schemaVersion = schemaVersion
        self.layouts = layouts
        self.lastAppliedID = lastAppliedID
        self.lastAppliedDisplays = lastAppliedDisplays
    }
}

/// A live normal (non-full-screen) desktop, as read from the WindowServer.
public struct SpaceInfo: Hashable, Sendable {
    public var id: UInt64
    public var displayUUID: String
    public var indexOnDisplay: Int
    public var globalNumber: Int

    public init(id: UInt64, displayUUID: String, indexOnDisplay: Int, globalNumber: Int) {
        self.id = id
        self.displayUUID = displayUUID
        self.indexOnDisplay = indexOnDisplay
        self.globalNumber = globalNumber
    }
}

/// A window of a running app. Arrays of these are ordered front to back.
public struct WindowInfo: Hashable, Sendable {
    public var id: UInt32
    public var pid: Int32
    /// Bounds from CGWindowList (global points, top-left origin); nil if unknown.
    public var frame: CGRect?

    public init(id: UInt32, pid: Int32, frame: CGRect? = nil) {
        self.id = id
        self.pid = pid
        self.frame = frame
    }
}

public struct RunningApp: Hashable, Sendable {
    public var pid: Int32
    public var bundleID: String
    public var name: String

    public init(pid: Int32, bundleID: String, name: String) {
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
    }
}
