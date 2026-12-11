import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public enum PermissionState: String, Sendable {
    case granted, denied, notDetermined, appNotRunning
}

/// Permission checks for the window memory. Nothing here prompts unless asked to.
public enum OfficePermissions {
    /// Accessibility. `prompt: true` shows macOS' dialog if it is missing.
    public static func accessibility(prompt: Bool) -> Bool {
        guard prompt else { return AXIsProcessTrusted() }
        let key = "AXTrustedCheckOptionPrompt"  // value of kAXTrustedCheckOptionPrompt (a non-Sendable global)
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Automation of one Office app. `ask: true` lets macOS show its consent dialog (blocks until answered,
    /// so call it off the main thread). The app must be running for macOS to answer.
    public static func automation(bundleID: String, ask: Bool) -> PermissionState {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return .notDetermined }
        let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
        switch status {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notDetermined
        case OSStatus(procNotFound): return .appNotRunning
        default: return .notDetermined
        }
    }
}

/// Reads `{name, full name}` of every open document over Apple Events. Read-only scripts, only to the
/// three Office apps, only while the app runs, 5 s timeout. Scripts run one at a time on a private thread.
public final class AppleEventDocumentReader: OfficeDocumentReading, @unchecked Sendable {
    private let allowPrompt: @Sendable (String) -> Bool
    private let queue = DispatchQueue(label: "VDeskLayout.AppleEvents")

    /// `allowPrompt(bundleID)` decides whether macOS may show its Automation dialog for this reading.
    public init(allowPrompt: @escaping @Sendable (String) -> Bool = { _ in false }) {
        self.allowPrompt = allowPrompt
    }

    private static let collection: [String: String] = [
        "com.microsoft.Word": "document",
        "com.microsoft.Excel": "workbook",
        "com.microsoft.Powerpoint": "presentation",
    ]

    public func documents(bundleID: String) async -> [OfficeDocument]? {
        guard let noun = Self.collection[bundleID],
              !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else { return nil }
        let ask = allowPrompt(bundleID)
        return await withCheckedContinuation { continuation in
            queue.async {
                guard OfficePermissions.automation(bundleID: bundleID, ask: ask) == .granted,
                      // Check again just before sending: `tell application` would launch an app that just quit.
                      !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }
                let source = """
                with timeout of 5 seconds
                    tell application id "\(bundleID)" to get {name, full name} of every \(noun)
                end timeout
                """
                var error: NSDictionary?
                guard let result = NSAppleScript(source: source)?.executeAndReturnError(&error), error == nil,
                      result.numberOfItems == 2,
                      let names = result.atIndex(1), let fullNames = result.atIndex(2),
                      names.numberOfItems == fullNames.numberOfItems else {
                    continuation.resume(returning: nil)
                    return
                }
                let count = names.numberOfItems
                let docs = count == 0 ? [] : (1...count).map {
                    OfficeDocument(name: names.atIndex($0)?.stringValue ?? "",
                                   fullName: fullNames.atIndex($0)?.stringValue ?? "")
                }
                continuation.resume(returning: docs)
            }
        }
    }
}

/// When the costly full window scan must run again (pure, tested).
public enum WindowScanPolicy {
    public struct Scan: Equatable, Sendable {
        public var windowCount: Int
        public var found: Int
        public var at: Date

        public init(windowCount: Int, found: Int, at: Date) {
            self.windowCount = windowCount
            self.found = found
            self.at = at
        }
    }

    /// An empty result is retried after this long (it may predate the Accessibility grant).
    public static let emptyRetry: TimeInterval = 60
    /// Every cache is refreshed after this long, in case a window was missed.
    public static let maxAge: TimeInterval = 600

    public static func needsScan(lastScan: Scan?, windowCount: Int, trusted: Bool, now: Date) -> Bool {
        guard trusted else { return false }
        guard let last = lastScan else { return true }
        let age = now.timeIntervalSince(last.at)
        if windowCount > last.windowCount { return true }
        if last.found == 0 && windowCount > 0 && age > emptyRetry { return true }
        return age > maxAge
    }
}

/// Finds an app's windows on every desktop through Accessibility. The full remote-token scan (element IDs
/// 0..<3000) is costly, so found elements are cached per pid; `WindowScanPolicy` decides when to scan again.
public final class AXOfficeWindowReader: OfficeWindowReading, @unchecked Sendable {
    private struct Cache {
        var scan: WindowScanPolicy.Scan
        var elements: [UInt32: AXUIElement]
    }

    private let lock = NSLock()
    private var cache: [Int32: Cache] = [:]
    public static let scanLimit: UInt64 = 3000

    public init() {}

    public func windows(pid: Int32) -> [OfficeWindow] {
        elements(pid: pid).compactMap { id, element in
            guard let frame = Self.frame(of: element) else { return nil }
            return OfficeWindow(id: id, title: Self.string(element, kAXTitleAttribute) ?? "", frame: frame)
        }.sorted { $0.id < $1.id }
    }

    /// The AX element of one window, for setting its frame. Rescans at most once per `rescanPause` per pid,
    /// so an app whose windows cannot be found does not trigger a full scan for every window.
    public func element(windowID: UInt32, pid: Int32) -> AXUIElement? {
        let cached = lock.withLock { cache[pid] }
        if let element = cached?.elements[windowID] { return element }
        if let cached, Date().timeIntervalSince(cached.scan.at) < Self.rescanPause { return nil }
        lock.withLock { cache[pid] = nil }  // force a rescan
        return elements(pid: pid)[windowID]
    }

    public static let rescanPause: TimeInterval = 10

    /// AX calls to a hung app give up after this long instead of the default ~6 s.
    public static let messagingTimeout: Float = 0.5

    /// Forgets a process (call when it quits).
    public func forget(pid: Int32) { lock.withLock { cache[pid] = nil } }

    private func elements(pid: Int32) -> [UInt32: AXUIElement] {
        let count = Self.layerZeroWindowCount(pid: pid)
        let cached = lock.withLock { cache[pid] }
        let now = Date()
        guard WindowScanPolicy.needsScan(lastScan: cached?.scan, windowCount: count, trusted: AXIsProcessTrusted(), now: now)
        else {
            guard var cached else { return [:] }
            // Drop elements whose window is gone.
            cached.elements = cached.elements.filter { Self.frame(of: $0.value) != nil }
            cached.scan.windowCount = min(cached.scan.windowCount, count)
            lock.withLock { cache[pid] = cached }
            return cached.elements
        }
        var found: [UInt32: AXUIElement] = [:]
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.messagingTimeout)
        for element in (Self.value(app, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
            if let id = SkyLightBridge.axWindowID(element) { found[id] = element }
        }
        for elementID in 0..<Self.scanLimit {
            guard let element = SkyLightBridge.remoteTokenElement(pid: pid, elementID: elementID) else { continue }
            AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
            var role: AnyObject?
            let error = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
            // A hung or dead app: stop instead of waiting on up to 3000 more calls.
            if error == .cannotComplete { break }
            guard error == .success, role as? String == kAXWindowRole,
                  let id = SkyLightBridge.axWindowID(element), found[id] == nil else { continue }
            found[id] = element
        }
        let ms = Int(Date().timeIntervalSince(now) * 1000)
        NSLog("VDeskLayout: window scan pid %d found %d windows in %d ms", pid, found.count, ms)
        lock.withLock { cache[pid] = Cache(scan: .init(windowCount: count, found: found.count, at: now), elements: found) }
        return found
    }

    static func layerZeroWindowCount(pid: Int32) -> Int {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.filter {
            ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid
                && ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0
        }.count
    }

    static func value(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? { value(element, attribute) as? String }

    static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = value(element, kAXPositionAttribute), let size = value(element, kAXSizeAttribute)
        else { return nil }
        var point = CGPoint.zero
        var extent = CGSize.zero
        // swiftlint:disable force_cast
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        // swiftlint:enable force_cast
        return CGRect(origin: point, size: extent)
    }
}
