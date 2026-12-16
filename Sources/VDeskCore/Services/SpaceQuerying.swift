import AppKit
import CoreGraphics

/// Read-only view of displays, desktops, apps and windows. Faked in tests.
public protocol SpaceQuerying: Sendable {
    func currentDisplaySet() -> DisplaySet
    /// Normal desktops only, in Mission Control order.
    func desktops() -> [SpaceInfo]
    func fullscreenSpaceIDs() -> Set<UInt64>
    /// Regular (Dock) apps, excluding this process.
    func regularApps() -> [RunningApp]
    /// Layer-0 windows larger than 100×100, front to back, on any Space.
    func windows(pid: Int32) -> [WindowInfo]
    func spaces(ofWindow id: UInt32) -> [UInt64]
}

public struct SystemSpaceService: SpaceQuerying {
    public init() {}

    public func currentDisplaySet() -> DisplaySet {
        DisplaySet(activeDisplayIDs().compactMap { id in
            guard let uuid = Self.uuid(of: id) else { return nil }
            return DisplayInfo(uuid: uuid, name: Self.name(of: id))
        })
    }

    public func desktops() -> [SpaceInfo] { parseSpaces().desktops }

    public func fullscreenSpaceIDs() -> Set<UInt64> { parseSpaces().fullscreen }

    /// The Space each display shows now ("Current Space"), by display UUID.
    public func currentSpaces() -> [String: UInt64] {
        var result: [String: UInt64] = [:]
        for display in SkyLightBridge.managedDisplaySpaces() {
            var identifier = display["Display Identifier"] as? String ?? "?"
            if identifier == "Main" { identifier = Self.uuid(of: CGMainDisplayID()) ?? identifier }
            if let current = display["Current Space"] as? [String: Any],
               let id = (current["ManagedSpaceID"] as? NSNumber)?.uint64Value {
                result[identifier] = id
            }
        }
        return result
    }

    public func regularApps() -> [RunningApp] {
        let own = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, app.processIdentifier != own,
                  let bundleID = app.bundleIdentifier else { return nil }
            return RunningApp(pid: app.processIdentifier, bundleID: bundleID,
                              name: app.localizedName ?? bundleID)
        }
    }

    public func windows(pid: Int32) -> [WindowInfo] {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width > 100, bounds.height > 100 else { return nil }
            return WindowInfo(id: id, pid: pid, frame: bounds)
        }
    }

    public func spaces(ofWindow id: UInt32) -> [UInt64] { SkyLightBridge.spaces(ofWindow: id) }

    // MARK: - Helpers

    /// Active displays, with each mirror set reduced to its primary display.
    private func activeDisplayIDs() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).filter { CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }
    }

    static func uuid(of id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    static func name(of id: CGDirectDisplayID) -> String {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }?.localizedName ?? "Skjerm \(id)"
    }

    private func parseSpaces() -> (desktops: [SpaceInfo], fullscreen: Set<UInt64>) {
        var desktops: [SpaceInfo] = []
        var fullscreen: Set<UInt64> = []
        var global = 0
        for display in SkyLightBridge.managedDisplaySpaces() {
            var identifier = display["Display Identifier"] as? String ?? "?"
            if identifier == "Main" { identifier = Self.uuid(of: CGMainDisplayID()) ?? identifier }
            var index = 0
            for space in display["Spaces"] as? [[String: Any]] ?? [] {
                guard let id = (space["ManagedSpaceID"] as? NSNumber)?.uint64Value else { continue }
                if (space["type"] as? NSNumber)?.intValue == 4 {
                    fullscreen.insert(id)
                    continue
                }
                index += 1
                global += 1
                desktops.append(SpaceInfo(id: id, displayUUID: identifier, indexOnDisplay: index, globalNumber: global))
            }
        }
        return (desktops, fullscreen)
    }
}
