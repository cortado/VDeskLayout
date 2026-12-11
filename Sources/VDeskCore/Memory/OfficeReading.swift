import CoreGraphics
import Foundation

/// A document as Office reports it over Apple Events.
public struct OfficeDocument: Hashable, Sendable {
    public var name: String
    /// Path or URL; empty for a document that was never saved.
    public var fullName: String

    public init(name: String, fullName: String) {
        self.name = name
        self.fullName = fullName
    }
}

/// A window as found through Accessibility.
public struct OfficeWindow: Hashable, Sendable {
    public var id: UInt32
    public var title: String
    public var frame: CGRect

    public init(id: UInt32, title: String, frame: CGRect) {
        self.id = id
        self.title = title
        self.frame = frame
    }
}

public protocol OfficeDocumentReading: Sendable {
    /// Nil on timeout, missing permission or any error.
    func documents(bundleID: String) async -> [OfficeDocument]?
}

public protocol OfficeWindowReading: Sendable {
    /// All windows of the process, on every desktop.
    func windows(pid: Int32) -> [OfficeWindow]
}

/// Combines the document list and the windows of one Office app into one reading.
public enum OfficeReader {
    public static func read(bundleID: String, pid: Int32, documents: OfficeDocumentReading,
                            windows: OfficeWindowReading, spaces: SpaceQuerying) async -> [ReadDocument]? {
        guard let docs = await documents.documents(bundleID: bundleID) else { return nil }
        let found = windows.windows(pid: pid)
        let desktops = spaces.desktops()
        let displaySet = spaces.currentDisplaySet()
        let saved = docs.filter { !$0.fullName.isEmpty }
        let pairs = DocumentMatcher.assign(windowTitles: found.map(\.title), documentNames: saved.map(\.name))
        return zip(saved, pairs).map { doc, index in
            var placement: DocumentPlacement?
            if let index {
                let window = found[index]
                let on = spaces.spaces(ofWindow: window.id)
                // Same rule as Snapshotter: exactly one normal desktop.
                if on.count == 1, let desktop = desktops.first(where: { $0.id == on[0] }) {
                    placement = DocumentPlacement(
                        desktop: DesktopRef(displayUUID: desktop.displayUUID, indexOnDisplay: desktop.indexOnDisplay,
                                            globalNumber: desktop.globalNumber),
                        frame: Frame(window.frame), displaySet: displaySet)
                }
            }
            return ReadDocument(name: doc.name, fullName: doc.fullName, placement: placement)
        }
    }
}
