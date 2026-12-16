// Fallback mover: holds the window by its title bar with synthesized mouse events and presses
// "Switch to Desktop N"; the WindowServer carries a dragged window along to the new desktop.
// Needs Accessibility. Visible to the user (the screen switches), so it only runs when bridged fails.
//
// Adapted from spacemove (https://github.com/leeovery/spacemove) `moveByDragging`,
// MIT License, © Lee Overy. See THIRD_PARTY_LICENSES.

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public struct DragMover: WindowMoving {
    private let spaces: SpaceQuerying

    public init(spaces: SpaceQuerying) { self.spaces = spaces }

    public func move(window: UInt32, to space: SpaceInfo) async -> MoveOutcome {
        guard AXIsProcessTrusted() else { return .failed("Mangler Tilgjengelighet") }
        guard let targetKey = SkyLightBridge.desktopHotKey(number: space.globalNumber) else {
            return .failed("Snarvei for skrivebord \(space.globalNumber) mangler")
        }
        let desktops = spaces.desktops()
        let startSpace = SkyLightBridge.activeSpace()
        let start = desktops.first { $0.id == startSpace }
        let frontApp = await MainActor.run { NSWorkspace.shared.frontmostApplication }
        guard let windowSpace = spaces.spaces(ofWindow: window).first,
              let source = desktops.first(where: { $0.id == windowSpace }) else {
            return .failed("Vinduet ligger ikke på et skrivebord")
        }

        // From here on the screen may change; every exit puts the user back where they were.
        let outcome = await dragAcross(window: window, from: source, to: space, key: targetKey)
        if SkyLightBridge.activeSpace() != startSpace {
            if let start {
                _ = await switchTo(start)
            } else if let frontApp {
                // Started on a full-screen Space (no "Desktop N" shortcut): re-activating the app
                // that was in front takes macOS back there.
                _ = await MainActor.run { frontApp.activate() }
            }
        }
        return outcome
    }

    private func dragAcross(window: UInt32, from source: SpaceInfo, to space: SpaceInfo,
                            key targetKey: (symbolic: Int32, keyCode: UInt16, flags: UInt32)) async -> MoveOutcome {
        // The window must be on screen and in front to be grabbed.
        if SkyLightBridge.activeSpace() != source.id {
            guard await switchTo(source) else { return .failed("Fikk ikke vist skrivebord \(source.globalNumber)") }
        }
        guard let pid = Self.owner(of: window) else { return .failed("Fant ikke vinduet") }
        Self.raise(window: window, pid: pid)
        try? await Task.sleep(for: .milliseconds(150))
        guard let frame = Self.frame(of: window) else { return .failed("Fant ikke vinduet") }

        let grab = CGPoint(x: frame.midX, y: frame.minY + 6)
        // Never press on another app's window, or on a control (tab, button, field) in this one.
        guard Self.frontWindow(at: grab) == window else { return .failed("Vinduet er dekket av et annet vindu") }
        guard Self.isDraggable(grab, pid: pid) else { return .failed("Fant ikke et sted å gripe vinduet") }

        let savedCursor = CGEvent(source: nil)?.location ?? grab
        Self.mouse(.mouseMoved, grab)
        try? await Task.sleep(for: .milliseconds(30))
        Self.mouse(.leftMouseDown, grab)
        try? await Task.sleep(for: .milliseconds(80))
        Self.mouse(.leftMouseDragged, CGPoint(x: grab.x + 1, y: grab.y))
        try? await Task.sleep(for: .milliseconds(80))
        await Self.press(targetKey)
        _ = await Self.waitUntil(1.0) { SkyLightBridge.activeSpace() == space.id }
        try? await Task.sleep(for: .milliseconds(150))
        Self.mouse(.leftMouseUp, CGPoint(x: grab.x + 1, y: grab.y))
        CGWarpMouseCursorPosition(savedCursor)
        CGAssociateMouseAndMouseCursorPosition(1)

        let moved = await Self.waitUntil(0.4) { spaces.spaces(ofWindow: window).contains(space.id) }
        return moved ? .moved(.drag) : .failed("Fikk ikke tak i vinduet")
    }

    // MARK: - Helpers

    private func switchTo(_ desktop: SpaceInfo) async -> Bool {
        guard let key = SkyLightBridge.desktopHotKey(number: desktop.globalNumber) else { return false }
        await Self.press(key)
        return await Self.waitUntil(1.0) { SkyLightBridge.activeSpace() == desktop.id }
    }

    private static func owner(of window: UInt32) -> pid_t? {
        guard let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[String: Any]])?.first else { return nil }
        return (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
    }

    /// Brings the window to the front through Accessibility.
    private static func raise(window: UInt32, pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let elements = value as? [AXUIElement],
              let element = elements.first(where: { SkyLightBridge.axWindowID($0) == window }) else { return }
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    /// The front-most visible window containing the point.
    private static func frontWindow(at point: CGPoint) -> UInt32? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return nil }
        for info in list {
            guard let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict), bounds.contains(point),
                  ((info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0 else { continue }
            return (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value
        }
        return nil
    }

    /// False when the point is on a control that would take the click instead of dragging the window.
    private static func isDraggable(_ point: CGPoint, pid: pid_t) -> Bool {
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &element) == .success,
              let element else { return true }
        var value: CFTypeRef?
        let role = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success ? value as? String : nil
        let subrole = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &value) == .success ? value as? String : nil
        let interactive: Set<String> = [kAXButtonRole, kAXTextFieldRole, kAXPopUpButtonRole, kAXMenuButtonRole,
                                        kAXCheckBoxRole, kAXRadioButtonRole, kAXComboBoxRole, kAXTabGroupRole,
                                        kAXTextAreaRole, "AXLink", "AXSearchField", "AXSegmentedControl"]
        return !(role.map(interactive.contains) ?? false) && subrole != "AXTabButton"
    }

    private static func frame(of window: UInt32) -> CGRect? {
        guard let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[String: Any]])?.first,
              let dict = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: dict)
    }

    private static func mouse(_ type: CGEventType, _ point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    /// Presses a "Switch to Desktop N" shortcut, enabling it for the moment if the user turned it off.
    static func press(_ key: (symbolic: Int32, keyCode: UInt16, flags: UInt32)) async {
        let wasEnabled = SkyLightBridge.isHotKeyEnabled(key.symbolic)
        if !wasEnabled { SkyLightBridge.setHotKeyEnabled(key.symbolic, true) }
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key.keyCode, keyDown: down)
            event?.flags = CGEventFlags(rawValue: UInt64(key.flags))
            event?.post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(10))
        }
        if !wasEnabled {
            try? await Task.sleep(for: .milliseconds(100))
            SkyLightBridge.setHotKeyEnabled(key.symbolic, false)
        }
    }

    private static func waitUntil(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        } while Date() < deadline
        return condition()
    }
}

/// Tries each mover in order; the first success wins. If all fail, the reasons are joined.
public struct ChainedMover: WindowMoving {
    private let movers: [WindowMoving]

    public init(_ movers: [WindowMoving]) { self.movers = movers }

    public func move(window: UInt32, to space: SpaceInfo) async -> MoveOutcome {
        var reasons: [String] = []
        for mover in movers {
            let outcome = await mover.move(window: window, to: space)
            switch outcome {
            case .moved: return outcome
            case .failed(let reason): reasons.append(reason)
            }
        }
        return .failed(reasons.joined(separator: "; "))
    }

    public func finish() async {
        for mover in movers { await mover.finish() }
    }
}

public enum Movers {
    /// Which movers to try, in order. macOS 27.3 rejects bridged moves from other apps, so from then on
    /// Dock goes first; before that, bridged (silent) first. Drag is the last resort unless turned off.
    public static func order(os: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
                             allowDrag: Bool) -> [MoveMethod] {
        let bridgedBlocked = (os.majorVersion, os.minorVersion) >= (27, 3)
        return (bridgedBlocked ? [.dock] : [.bridged, .dock]) + (allowDrag ? [.drag] : [])
    }

    public static func system(spaces: SpaceQuerying, allowDrag: Bool = true) -> WindowMoving {
        ChainedMover(order(allowDrag: allowDrag).map { method -> WindowMoving in
            switch method {
            case .bridged: BridgedMover(spaces: spaces)
            case .dock: DockMover(spaces: spaces)
            case .drag: DragMover(spaces: spaces)
            }
        })
    }
}
