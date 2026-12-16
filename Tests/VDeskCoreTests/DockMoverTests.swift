import Foundation
import Testing
@testable import VDeskCore

/// Simulates Dock: pressing a desktop shortcut shows that desktop on its display, and carries the armed window along.
final class FakeDock: DockDriving, @unchecked Sendable {
    enum Event: Equatable { case arm(UInt32), clear(UInt32), press(Int), activate(Int32) }
    private let lock = NSLock()
    private let spaces: FakeSpaces
    var available = true
    var hotKeys: Set<Int> = Set(1...16)
    var carriesWindow = true
    var frontPID: Int32? = 42
    private var armed: UInt32?
    private var _current: [String: UInt64]
    private var _focused: String
    private var _events: [Event] = []
    var events: [Event] { lock.withLock { _events } }

    /// `shown`: the desktop number each display shows; the first one has focus.
    init(spaces: FakeSpaces, shown: [Int]) {
        self.spaces = spaces
        let infos = shown.map { spaces.desktop($0) }
        _current = Dictionary(uniqueKeysWithValues: infos.map { ($0.displayUUID, $0.id) })
        _focused = infos[0].displayUUID
    }
    convenience init(spaces: FakeSpaces, activeDesktop: Int) { self.init(spaces: spaces, shown: [activeDesktop]) }

    /// Puts the focused display on a full-screen Space (not a desktop).
    func showFullScreen(_ id: UInt64) { lock.withLock { _current[_focused] = id } }

    func hasHotKey(desktop: Int) -> Bool { hotKeys.contains(desktop) }
    func arm(window: UInt32) { lock.withLock { armed = window; _events.append(.arm(window)) } }
    func clear(window: UInt32) { lock.withLock { armed = nil; _events.append(.clear(window)) } }
    func currentSpaces() -> [String: UInt64] { lock.withLock { _current } }
    func activeSpace() -> UInt64 { lock.withLock { _current[_focused] ?? 0 } }
    func frontmostPID() -> Int32? { frontPID }
    func activate(pid: Int32) { lock.withLock { _events.append(.activate(pid)) } }
    func pressDesktop(_ number: Int) async {
        let target = spaces.desktop(number)
        let window: UInt32? = lock.withLock {
            _events.append(.press(number))
            let switched = _current[target.displayUUID] != target.id
            _current[target.displayUUID] = target.id
            _focused = target.displayUUID
            return switched && carriesWindow ? armed : nil
        }
        if let window { spaces.setSpaces(ofWindow: window, [target.id]) }
    }
}

@Suite struct DockMoverTests {
    let fake = FakeSpaces(desktopCount: 6)

    func mover(_ dock: FakeDock) -> DockMover {
        DockMover(spaces: fake, dock: dock, timeout: .milliseconds(200), pollInterval: .milliseconds(10))
    }

    @Test func movesArmedWindowToTarget() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(7, [101])])
        let dock = FakeDock(spaces: fake, activeDesktop: 1)
        let outcome = await mover(dock).move(window: 7, to: fake.desktop(3))
        #expect(outcome == .moved(.dock))
        #expect(fake.spaces(ofWindow: 7) == [103])
        #expect(dock.events == [.arm(7), .press(3), .clear(7)])
    }

    @Test func switchesAwayFirstWhenTargetIsActiveDesktop() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(7, [104])])
        let dock = FakeDock(spaces: fake, activeDesktop: 2)
        let outcome = await mover(dock).move(window: 7, to: fake.desktop(2))
        #expect(outcome == .moved(.dock))
        #expect(dock.events == [.press(4), .arm(7), .press(2), .clear(7)])
    }

    @Test func failsWithoutShortcutForTarget() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(7, [101])])
        let dock = FakeDock(spaces: fake, activeDesktop: 1)
        dock.hotKeys = [1, 2]
        let outcome = await mover(dock).move(window: 7, to: fake.desktop(5))
        #expect(outcome == .failed("Snarvei for skrivebord 5 mangler"))
        #expect(dock.events.isEmpty)
    }

    @Test func clearsDockStateWhenWindowDoesNotMove() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(7, [101])])
        let dock = FakeDock(spaces: fake, activeDesktop: 1)
        dock.carriesWindow = false
        let outcome = await mover(dock).move(window: 7, to: fake.desktop(3))
        #expect(outcome == .failed("Dock flyttet ikke vinduet"))
        #expect(dock.events.last == .clear(7))
    }

    @Test func failsWhenUnavailable() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(7, [101])])
        let dock = FakeDock(spaces: fake, activeDesktop: 1)
        dock.available = false
        let outcome = await mover(dock).move(window: 7, to: fake.desktop(3))
        #expect(outcome == .failed("Dock-flytting finnes ikke i denne macOS-versjonen"))
    }

    @Test func finishReturnsToStartDesktopOnce() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(7, [101]), (8, [101])])
        let dock = FakeDock(spaces: fake, activeDesktop: 1)
        let m = mover(dock)
        _ = await m.move(window: 7, to: fake.desktop(3))
        _ = await m.move(window: 8, to: fake.desktop(5))
        await m.finish()
        await m.finish()
        #expect(dock.events == [.arm(7), .press(3), .clear(7), .arm(8), .press(5), .clear(8), .press(1)])
        #expect(dock.currentSpaces() == ["D1": 101])
    }

    @Test func fullScreenStartReactivatesFrontApp() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(7, [101]), (8, [102])])
        let dock = FakeDock(spaces: fake, activeDesktop: 1)
        dock.showFullScreen(999)
        let m = mover(dock)
        _ = await m.move(window: 7, to: fake.desktop(3))
        _ = await m.move(window: 8, to: fake.desktop(5))
        await m.finish()
        #expect(dock.events == [.arm(7), .press(3), .clear(7), .arm(8), .press(5), .clear(8), .activate(42)])
    }

    func twoDisplays() -> FakeSpaces {
        let f = FakeSpaces()
        f.allDesktops = [
            SpaceInfo(id: 11, displayUUID: "A", indexOnDisplay: 1, globalNumber: 1),
            SpaceInfo(id: 12, displayUUID: "A", indexOnDisplay: 2, globalNumber: 2),
            SpaceInfo(id: 21, displayUUID: "B", indexOnDisplay: 1, globalNumber: 3),
            SpaceInfo(id: 22, displayUUID: "B", indexOnDisplay: 2, globalNumber: 4),
        ]
        return f
    }

    @Test func switchesAwayFirstWhenTargetIsShownOnOtherDisplay() async {
        let f = twoDisplays()
        f.addApp(pid: 1, bundleID: "a", name: "A", windows: [(7, [22])])
        let dock = FakeDock(spaces: f, shown: [1, 3])
        let m = DockMover(spaces: f, dock: dock, timeout: .milliseconds(200), pollInterval: .milliseconds(10))
        #expect(await m.move(window: 7, to: f.desktop(3)) == .moved(.dock))
        #expect(dock.events == [.press(4), .arm(7), .press(3), .clear(7)])
    }

    @Test func finishRestoresEveryDisplayFocusedLast() async {
        let f = twoDisplays()
        f.addApp(pid: 1, bundleID: "a", name: "A", windows: [(7, [11]), (8, [21])])
        let dock = FakeDock(spaces: f, shown: [1, 3])
        let m = DockMover(spaces: f, dock: dock, timeout: .milliseconds(200), pollInterval: .milliseconds(10))
        _ = await m.move(window: 7, to: f.desktop(2))
        _ = await m.move(window: 8, to: f.desktop(4))
        await m.finish()
        #expect(Array(dock.events.suffix(2)) == [.press(3), .press(1)])
        #expect(dock.currentSpaces() == ["A": 11, "B": 21])
    }

    @Test func failsFastBetweenDisplays() async {
        let f = twoDisplays()
        f.addApp(pid: 1, bundleID: "a", name: "A", windows: [(7, [11])])
        let dock = FakeDock(spaces: f, shown: [1, 3])
        let m = DockMover(spaces: f, dock: dock, timeout: .milliseconds(200), pollInterval: .milliseconds(10))
        #expect(await m.move(window: 7, to: f.desktop(4)) == .failed("Dock-ruten flytter ikke mellom skjermer"))
        #expect(dock.events.isEmpty)
    }

    @Test func finishDoesNothingWithoutMoves() async {
        let dock = FakeDock(spaces: fake, activeDesktop: 1)
        await mover(dock).finish()
        #expect(dock.events.isEmpty)
    }
}

@Suite struct MoverOrderTests {
    @Test func skipsBridgedFrom27_3() {
        let os = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
        #expect(Movers.order(os: os, allowDrag: true) == [.dock, .drag])
        #expect(Movers.order(os: os, allowDrag: false) == [.dock])
    }
    @Test func keepsBridgedFirstBefore27_3() {
        let os = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1)
        #expect(Movers.order(os: os, allowDrag: true) == [.bridged, .dock, .drag])
    }
}
