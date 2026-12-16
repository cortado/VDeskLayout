// Dock mover (macOS 27.3+): asks Dock to treat the window as being dragged, then presses
// "Switch to Desktop N"; Dock carries the window to that desktop. Works with SIP on and needs no
// mouse. The screen switches visibly; `finish()` takes the user back to where they started.
//
// Route reported by the community after macOS 27.3 blocked bridged moves (mikker/Dinky#96).

import AppKit
import Foundation

/// The system calls DockMover needs, so its logic can be tested with a fake.
public protocol DockDriving: Sendable {
    var available: Bool { get }
    func hasHotKey(desktop: Int) -> Bool
    func arm(window: UInt32)
    func clear(window: UInt32)
    func pressDesktop(_ number: Int) async
    /// The Space each display shows now, by display UUID.
    func currentSpaces() -> [String: UInt64]
    /// The Space shown on the display that has focus.
    func activeSpace() -> UInt64
    func frontmostPID() -> Int32?
    func activate(pid: Int32)
}

public struct SystemDock: DockDriving {
    public init() {}
    public var available: Bool { SkyLightBridge.dockDragAvailable }
    public func hasHotKey(desktop: Int) -> Bool { SkyLightBridge.desktopHotKey(number: desktop) != nil }
    public func arm(window: UInt32) { SkyLightBridge.dockDragMessage(1, window: window) }
    public func clear(window: UInt32) { SkyLightBridge.dockDragMessage(2, window: window) }
    public func pressDesktop(_ number: Int) async {
        guard let key = SkyLightBridge.desktopHotKey(number: number) else { return }
        await DragMover.press(key)
    }
    public func currentSpaces() -> [String: UInt64] { SystemSpaceService().currentSpaces() }
    public func activeSpace() -> UInt64 { SkyLightBridge.activeSpace() }
    public func frontmostPID() -> Int32? { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    public func activate(pid: Int32) { NSRunningApplication(processIdentifier: pid)?.activate() }
}

public final class DockMover: WindowMoving, @unchecked Sendable {
    /// Where the user was before the first move: what each display showed, which Space had focus,
    /// and the app in front (to get back to a full-screen Space, which has no desktop shortcut).
    private struct Start {
        var spaces: [String: UInt64]
        var focused: UInt64
        var frontPID: Int32?
    }

    private let spaces: SpaceQuerying
    private let dock: DockDriving
    private let timeout: Duration
    private let pollInterval: Duration
    private let lock = NSLock()
    private var start: Start?

    public init(spaces: SpaceQuerying, dock: DockDriving = SystemDock(),
                timeout: Duration = .milliseconds(1500), pollInterval: Duration = .milliseconds(30)) {
        self.spaces = spaces
        self.dock = dock
        self.timeout = timeout
        self.pollInterval = pollInterval
    }

    public func move(window: UInt32, to target: SpaceInfo) async -> MoveOutcome {
        guard dock.available else { return .failed("Dock-flytting finnes ikke i denne macOS-versjonen") }
        guard dock.hasHotKey(desktop: target.globalNumber) else {
            return .failed("Snarvei for skrivebord \(target.globalNumber) mangler")
        }
        let desktops = spaces.desktops()
        guard let sourceID = spaces.spaces(ofWindow: window).first,
              let source = desktops.first(where: { $0.id == sourceID }) else {
            return .failed("Vinduet ligger ikke på et skrivebord")
        }
        guard source.displayUUID == target.displayUUID else {
            return .failed("Dock-ruten flytter ikke mellom skjermer")
        }
        lock.withLock {
            if start == nil {
                start = Start(spaces: dock.currentSpaces(), focused: dock.activeSpace(), frontPID: dock.frontmostPID())
            }
        }
        // Pressing the shortcut for the desktop a display already shows does nothing: go to the window first.
        if dock.currentSpaces()[target.displayUUID] == target.id {
            guard dock.hasHotKey(desktop: source.globalNumber) else {
                return .failed("Snarvei for skrivebord \(source.globalNumber) mangler")
            }
            await dock.pressDesktop(source.globalNumber)
            guard await waitUntil({ self.dock.currentSpaces()[source.displayUUID] == source.id }) else {
                return .failed("Fikk ikke vist skrivebord \(source.globalNumber)")
            }
        }
        // No return or throw between arm and clear: Dock must never be left "dragging".
        dock.arm(window: window)
        await dock.pressDesktop(target.globalNumber)
        let moved = await waitUntil { self.spaces.spaces(ofWindow: window) == [target.id] }
        dock.clear(window: window)
        return moved ? .moved(.dock) : .failed("Dock flyttet ikke vinduet")
    }

    /// Puts every display back on the desktop it showed, the focused display last so it keeps focus.
    /// If the user started on a full-screen Space, re-activates the app that was in front instead.
    public func finish() async {
        let saved: Start? = lock.withLock {
            defer { start = nil }
            return start
        }
        guard let saved else { return }
        let desktops = spaces.desktops()
        let restores = saved.spaces
            .compactMap { display, id in desktops.first { $0.id == id }.map { (display, $0) } }
            .sorted { ($0.1.id == saved.focused ? 1 : 0) < ($1.1.id == saved.focused ? 1 : 0) }
        for (display, desktop) in restores
        where dock.currentSpaces()[display] != desktop.id && dock.hasHotKey(desktop: desktop.globalNumber) {
            await dock.pressDesktop(desktop.globalNumber)
            _ = await waitUntil { self.dock.currentSpaces()[display] == desktop.id }
        }
        if !desktops.contains(where: { $0.id == saved.focused }), let pid = saved.frontPID {
            dock.activate(pid: pid)
        }
    }

    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        repeat {
            if condition() { return true }
            if Task.isCancelled { break }
            try? await Task.sleep(for: pollInterval)
        } while clock.now < deadline
        return condition()
    }
}
