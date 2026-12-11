import CoreGraphics
import Foundation

/// The Office apps the window memory watches. Apple Events are never sent to any other app.
public enum OfficeApps {
    public static let bundleIDs: [String] = ["com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint"]
}

/// A window frame in global screen points (top-left origin, as AX and CGWindowList use).
public struct Frame: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(_ rect: CGRect) {
        self.init(x: rect.origin.x, y: rect.origin.y, width: rect.width, height: rect.height)
    }

    public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

/// Where a document's window was last seen.
public struct DocumentPlacement: Codable, Hashable, Sendable {
    public var desktop: DesktopRef
    public var frame: Frame
    /// The displays connected when the frame was read; the frame is only restored on the same set.
    public var displaySet: DisplaySet

    public init(desktop: DesktopRef, frame: Frame, displaySet: DisplaySet) {
        self.desktop = desktop
        self.frame = frame
        self.displaySet = displaySet
    }
}

/// One open (or remembered) Office document.
public struct RememberedDocument: Codable, Hashable, Sendable {
    public var bundleID: String
    /// As Office reports it, with extension, e.g. "Roadmap.xlsx".
    public var name: String
    /// Local path or SharePoint/OneDrive URL; what is opened again on restore.
    public var fullName: String
    /// Nil if no window was ever matched to the document.
    public var placement: DocumentPlacement?
    public var lastSeen: Date

    public init(bundleID: String, name: String, fullName: String, placement: DocumentPlacement?, lastSeen: Date) {
        self.bundleID = bundleID
        self.name = name
        self.fullName = fullName
        self.placement = placement
        self.lastSeen = lastSeen
    }
}

/// What the memory knows about one Office app.
public struct AppMemory: Codable, Hashable, Sendable {
    public var bundleID: String
    public var appName: String
    /// Documents open now (while the app runs).
    public var open: [RememberedDocument]
    /// Documents that were open when the app quit, waiting for Rune to restore or forget them.
    public var pending: [RememberedDocument]
    /// True once the notification for the current `pending` has been posted.
    public var notified: Bool

    public init(bundleID: String, appName: String, open: [RememberedDocument] = [],
                pending: [RememberedDocument] = [], notified: Bool = false) {
        self.bundleID = bundleID
        self.appName = appName
        self.open = open
        self.pending = pending
        self.notified = notified
    }
}

/// The whole contents of window-memory.json.
public struct WindowMemoryFile: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var apps: [AppMemory] = []

    public init(schemaVersion: Int = 1, apps: [AppMemory] = []) {
        self.schemaVersion = schemaVersion
        self.apps = apps
    }
}
