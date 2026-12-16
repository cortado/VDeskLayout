import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public protocol DocumentOpening: Sendable {
    /// Opens a path or URL in the given app (launching it if needed). True if the request was accepted.
    func open(fullName: String, bundleID: String) async -> Bool
}

public protocol FrameSetting: Sendable {
    func setFrame(_ frame: CGRect, window: UInt32, pid: Int32) -> Bool
}

public struct RestoreResult: Hashable, Sendable {
    public enum Outcome: Hashable, Sendable {
        case restored
        /// Open (and moved where possible), but not fully placed; the reason is shown to Rune.
        case openedOnly(String)
        case failed(String)
    }

    public var name: String
    public var outcome: Outcome

    public init(name: String, outcome: Outcome) {
        self.name = name
        self.outcome = outcome
    }
}

/// Opens remembered documents again and puts each window on its desktop and frame (spec §5.4).
public struct WindowRestorer: Sendable {
    private let spaces: SpaceQuerying
    private let windows: OfficeWindowReading
    private let opener: DocumentOpening
    private let frames: FrameSetting
    private let mover: WindowMoving
    private let launchTimeout: Duration
    private let canReadWindows: @Sendable () -> Bool

    /// `canReadWindows` is false without Accessibility: documents are then only opened, without waiting.
    public init(spaces: SpaceQuerying, windows: OfficeWindowReading, opener: DocumentOpening, frames: FrameSetting,
                mover: WindowMoving, launchTimeout: Duration = .seconds(30),
                canReadWindows: @escaping @Sendable () -> Bool = { true }) {
        self.canReadWindows = canReadWindows
        self.spaces = spaces
        self.windows = windows
        self.opener = opener
        self.frames = frames
        self.mover = mover
        self.launchTimeout = launchTimeout
    }

    public func restore(_ docs: [RememberedDocument], bundleID: String) async -> [RestoreResult] {
        var used: Set<UInt32> = []
        var results: [RestoreResult] = []
        for doc in docs {
            let outcome = await restore(doc, bundleID: bundleID, used: &used)
            results.append(RestoreResult(name: doc.name, outcome: outcome))
        }
        await mover.finish()
        return results
    }

    private func restore(_ doc: RememberedDocument, bundleID: String, used: inout Set<UInt32>) async -> RestoreResult.Outcome {
        guard canReadWindows() else {
            let opened = await opener.open(fullName: doc.fullName, bundleID: bundleID)
            return opened ? .openedOnly("mangler Tilgjengelighet") : .failed("Kunne ikke åpnes")
        }
        // Only an exact title counts as "already open", so a "Plan - Kopi" window is never taken for "Plan".
        var found = currentWindow(for: doc, bundleID: bundleID, excluding: used, exactOnly: true)
        if found == nil {
            // Windows that existed before opening may only match exactly; a status variant must be a new window.
            let before = Set(allWindows(bundleID: bundleID).map(\.0.id))
            guard await opener.open(fullName: doc.fullName, bundleID: bundleID) else { return .failed("Kunne ikke åpnes") }
            found = await waitForWindow(doc, bundleID: bundleID, excluding: used, variantsExcluding: before)
        }
        guard let (window, pid) = found else { return .failed("Åpnet ikke innen 30 s") }
        used.insert(window.id)

        guard let placement = doc.placement else { return .openedOnly("ingen kjent plassering") }
        guard let target = DesktopResolver.resolve(placement.desktop, in: spaces.desktops()) else {
            return .openedOnly("skrivebord \(placement.desktop.globalNumber) finnes ikke")
        }
        if !spaces.spaces(ofWindow: window.id).contains(target.id) {
            if case .failed(let reason) = await mover.move(window: window.id, to: target) {
                return .failed("Kunne ikke flyttes: \(reason)")
            }
        }
        guard placement.displaySet.sameDisplays(as: spaces.currentDisplaySet()) else {
            return .openedOnly("annen skjerm – størrelse ikke satt")
        }
        guard frames.setFrame(placement.frame.rect, window: window.id, pid: pid) else {
            return .failed("Størrelse kunne ikke settes")
        }
        return .restored
    }

    private func allWindows(bundleID: String) -> [(OfficeWindow, Int32)] {
        spaces.regularApps().filter { $0.bundleID == bundleID }.flatMap { app in
            windows.windows(pid: app.pid).map { ($0, app.pid) }
        }
    }

    private func currentWindow(for doc: RememberedDocument, bundleID: String, excluding used: Set<UInt32>,
                               exactOnly: Bool = false, variantsExcluding old: Set<UInt32> = []) -> (OfficeWindow, Int32)? {
        let candidates = allWindows(bundleID: bundleID).filter { !used.contains($0.0.id) }
        if let exact = candidates.first(where: { DocumentMatcher.isExact(windowTitle: $0.0.title, documentName: doc.name) }) {
            return exact
        }
        if exactOnly { return nil }
        return candidates.first {
            !old.contains($0.0.id) && DocumentMatcher.isVariant(windowTitle: $0.0.title, documentName: doc.name)
        }
    }

    private func waitForWindow(_ doc: RememberedDocument, bundleID: String, excluding used: Set<UInt32>,
                               variantsExcluding old: Set<UInt32>) async -> (OfficeWindow, Int32)? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: launchTimeout)
        while clock.now < deadline {
            if let found = currentWindow(for: doc, bundleID: bundleID, excluding: used, variantsExcluding: old) {
                return found
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return currentWindow(for: doc, bundleID: bundleID, excluding: used, variantsExcluding: old)
    }
}

/// Opens with LaunchServices in the given app, so SharePoint links open in Office, not the browser.
public struct WorkspaceDocumentOpener: DocumentOpening {
    public init() {}

    public func open(fullName: String, bundleID: String) async -> Bool {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        let url = fullName.hasPrefix("http://") || fullName.hasPrefix("https://")
            ? URL(string: fullName) ?? URL(string: fullName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
            : URL(fileURLWithPath: fullName)
        guard let url else { return false }
        do {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
            return true
        } catch {
            return false
        }
    }
}

/// Sets a window's position and size through Accessibility; works on other desktops too.
public struct AXFrameSetter: FrameSetting {
    private let reader: AXOfficeWindowReader

    public init(reader: AXOfficeWindowReader) { self.reader = reader }

    public func setFrame(_ frame: CGRect, window: UInt32, pid: Int32) -> Bool {
        guard let element = reader.element(windowID: window, pid: pid) else { return false }
        var origin = frame.origin
        var size = frame.size
        guard let position = AXValueCreate(.cgPoint, &origin), let extent = AXValueCreate(.cgSize, &size) else { return false }
        // Size, position, size: a large size change could otherwise push the position off its target.
        _ = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, extent)
        let moved = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
        let sized = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, extent)
        return moved == .success && sized == .success
    }
}
