import Foundation

public enum SkipReason: String, Sendable {
    case noWindow, notOnDesktop, fullscreen, allDesktops
}

public struct SkippedApp: Hashable, Sendable {
    public var appName: String
    public var reason: SkipReason

    public init(appName: String, reason: SkipReason) {
        self.appName = appName
        self.reason = reason
    }
}

/// Captures which desktop each running app is on.
public enum Snapshotter {
    /// The app's main desktop is that of its front-most window on exactly one normal desktop. Hidden helper
    /// windows (Electron, Teams) have no Space and are ignored. One entry per bundle ID.
    public static func snapshot(name: String, spaces: SpaceQuerying, now: Date) -> (layout: Layout, skipped: [SkippedApp]) {
        let desktops = spaces.desktops()
        let fullscreen = spaces.fullscreenSpaceIDs()
        var entries: [LayoutEntry] = []
        var skipped: [SkippedApp] = []
        var seen: Set<String> = []

        let apps = spaces.regularApps()
        func ref(_ desktop: SpaceInfo) -> DesktopRef {
            DesktopRef(displayUUID: desktop.displayUUID, indexOnDisplay: desktop.indexOnDisplay, globalNumber: desktop.globalNumber)
        }
        for app in apps where !seen.contains(app.bundleID) {
            seen.insert(app.bundleID)
            // All processes with this bundle ID, front window of the first process first.
            let windows = apps.filter { $0.bundleID == app.bundleID }.flatMap { spaces.windows(pid: $0.pid) }
            guard !windows.isEmpty else {
                skipped.append(SkippedApp(appName: app.name, reason: .noWindow))
                continue
            }
            let windowSpaces = windows.map { (window: $0, on: spaces.spaces(ofWindow: $0.id)) }
            // Windows on exactly one normal desktop, front to back.
            let placements: [WindowPlacement] = windowSpaces.compactMap { item in
                guard item.on.count == 1, let d = desktops.first(where: { $0.id == item.on[0] }) else { return nil }
                return WindowPlacement(windowID: item.window.id, desktop: ref(d), frame: item.window.frame.map(Frame.init))
            }
            if let front = placements.first {
                entries.append(LayoutEntry(bundleID: app.bundleID, appName: app.name,
                                           desktop: front.desktop, windows: placements))
            } else if windowSpaces.contains(where: { $0.on.count > 1 }) {
                skipped.append(SkippedApp(appName: app.name, reason: .allDesktops))
            } else if windowSpaces.contains(where: { $0.on.count == 1 && fullscreen.contains($0.on[0]) }) {
                skipped.append(SkippedApp(appName: app.name, reason: .fullscreen))
            } else {
                skipped.append(SkippedApp(appName: app.name, reason: .notOnDesktop))
            }
        }
        let layout = Layout(name: name, savedAt: now, displaySet: spaces.currentDisplaySet(), entries: entries)
        return (layout, skipped)
    }
}
