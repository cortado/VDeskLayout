import Foundation
import CoreGraphics
@testable import VDeskCore

/// In-memory stand-in for the WindowServer. Thread-safe so async engine code can mutate it.
final class FakeSpaces: SpaceQuerying, @unchecked Sendable {
    private let lock = NSLock()
    private var _displaySet = DisplaySet([DisplayInfo(uuid: "D1", name: "LS49C95xU")])
    private var _desktops: [SpaceInfo] = []
    private var _fullscreen: Set<UInt64> = []
    private var _apps: [RunningApp] = []
    private var _windows: [Int32: [WindowInfo]] = [:]
    private var _windowSpaces: [UInt32: [UInt64]] = [:]

    init(desktopCount: Int = 6, displayUUID: String = "D1") {
        _desktops = (1...desktopCount).map {
            SpaceInfo(id: UInt64(100 + $0), displayUUID: displayUUID, indexOnDisplay: $0, globalNumber: $0)
        }
    }

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }

    // MARK: Setup helpers

    var displaySet: DisplaySet {
        get { locked { _displaySet } }
        set { locked { _displaySet = newValue } }
    }
    var allDesktops: [SpaceInfo] {
        get { locked { _desktops } }
        set { locked { _desktops = newValue } }
    }
    var fullscreen: Set<UInt64> {
        get { locked { _fullscreen } }
        set { locked { _fullscreen = newValue } }
    }

    func desktop(_ number: Int) -> SpaceInfo { allDesktops.first { $0.globalNumber == number }! }

    /// Adds a running app with windows; each window is placed on the given space IDs.
    func addApp(pid: Int32, bundleID: String, name: String, windows: [(id: UInt32, spaces: [UInt64])]) {
        locked {
            _apps.append(RunningApp(pid: pid, bundleID: bundleID, name: name))
            _windows[pid, default: []] += windows.map { WindowInfo(id: $0.id, pid: pid) }
            for window in windows { _windowSpaces[window.id] = window.spaces }
        }
    }

    func setSpaces(ofWindow id: UInt32, _ spaces: [UInt64]) { locked { _windowSpaces[id] = spaces } }

    func setFrame(ofWindow id: UInt32, _ frame: CGRect) {
        locked {
            for (pid, list) in _windows {
                _windows[pid] = list.map { $0.id == id ? WindowInfo(id: id, pid: pid, frame: frame) : $0 }
            }
        }
    }

    // MARK: SpaceQuerying

    func currentDisplaySet() -> DisplaySet { displaySet }
    func desktops() -> [SpaceInfo] { allDesktops }
    func fullscreenSpaceIDs() -> Set<UInt64> { fullscreen }
    func regularApps() -> [RunningApp] { locked { _apps } }
    func windows(pid: Int32) -> [WindowInfo] { locked { _windows[pid] ?? [] } }
    func spaces(ofWindow id: UInt32) -> [UInt64] { locked { _windowSpaces[id] ?? [] } }
}

/// Moves windows inside a FakeSpaces and records every call. Windows in `failing` fail.
final class FakeMover: WindowMoving, @unchecked Sendable {
    private let lock = NSLock()
    private let spaces: FakeSpaces
    var failing: Set<UInt32> = []
    private var _calls: [(window: UInt32, space: UInt64)] = []
    var calls: [(window: UInt32, space: UInt64)] { lock.lock(); defer { lock.unlock() }; return _calls }

    init(spaces: FakeSpaces) { self.spaces = spaces }

    func move(window: UInt32, to space: SpaceInfo) async -> MoveOutcome {
        lock.withLock { _calls.append((window, space.id)) }
        if failing.contains(window) { return .failed("stub-feil") }
        spaces.setSpaces(ofWindow: window, [space.id])
        return .moved(.bridged)
    }
    private var _finishCount = 0
    var finishCount: Int { lock.withLock { _finishCount } }
    func finish() async { lock.withLock { _finishCount += 1 } }
}

/// Launch behaviour per bundle ID: add an app (optionally after a delay, optionally without windows) or throw.
final class FakeLauncher: AppLaunching, @unchecked Sendable {
    enum Behavior { case appear(pid: Int32, name: String, windows: [(id: UInt32, spaces: [UInt64])], after: Duration), fail }
    struct LaunchError: Error {}
    private let spaces: FakeSpaces
    var behaviors: [String: Behavior] = [:]
    private(set) var launched: [String] = []

    init(spaces: FakeSpaces) { self.spaces = spaces }

    func launch(bundleID: String) async throws {
        launched.append(bundleID)
        switch behaviors[bundleID] {
        case .fail?, nil:
            throw LaunchError()
        case let .appear(pid, name, windows, after)?:
            let spaces = self.spaces
            Task {
                try? await Task.sleep(for: after)
                spaces.addApp(pid: pid, bundleID: bundleID, name: name, windows: windows)
            }
        }
    }
}

/// Office document lists per bundle ID; nil = the reading fails.
final class FakeDocumentReader: OfficeDocumentReading, @unchecked Sendable {
    private let lock = NSLock()
    private var _docs: [String: [OfficeDocument]?] = [:]
    func set(_ bundleID: String, _ docs: [OfficeDocument]?) { lock.withLock { _docs[bundleID] = .some(docs) } }
    func documents(bundleID: String) async -> [OfficeDocument]? { lock.withLock { _docs[bundleID] ?? nil } }
}

/// AX windows per pid.
final class FakeWindowReader: OfficeWindowReading, @unchecked Sendable {
    private let lock = NSLock()
    private var _windows: [Int32: [OfficeWindow]] = [:]
    func set(_ pid: Int32, _ windows: [OfficeWindow]) { lock.withLock { _windows[pid] = windows } }
    func add(_ pid: Int32, _ window: OfficeWindow) { lock.withLock { _windows[pid, default: []].append(window) } }
    func windows(pid: Int32) -> [OfficeWindow] { lock.withLock { _windows[pid] ?? [] } }
}

/// Opens a document: after `delay`, adds a window titled like the document (and the app, if missing).
final class FakeOpener: DocumentOpening, @unchecked Sendable {
    private let lock = NSLock()
    let spaces: FakeSpaces
    let windows: FakeWindowReader
    let pid: Int32
    let bundleID: String
    var delay: Duration = .zero
    var never = false
    var nextWindowID: UInt32 = 900
    private var _opened: [String] = []
    var opened: [String] { lock.withLock { _opened } }

    init(spaces: FakeSpaces, windows: FakeWindowReader, pid: Int32, bundleID: String) {
        self.spaces = spaces
        self.windows = windows
        self.pid = pid
        self.bundleID = bundleID
    }

    func open(fullName: String, bundleID: String) async -> Bool {
        lock.withLock { _opened.append(fullName) }
        if never { return true }
        let id = lock.withLock { () -> UInt32 in nextWindowID += 1; return nextWindowID }
        let title = ((fullName as NSString).lastPathComponent as NSString).deletingPathExtension
        let pid = self.pid, delay = self.delay
        Task {
            try? await Task.sleep(for: delay)
            if !self.spaces.regularApps().contains(where: { $0.pid == pid }) {
                self.spaces.addApp(pid: pid, bundleID: self.bundleID, name: "Excel", windows: [])
            }
            self.spaces.setSpaces(ofWindow: id, [self.spaces.desktop(1).id])
            self.windows.add(pid, OfficeWindow(id: id, title: title, frame: CGRect(x: 0, y: 30, width: 819, height: 410)))
        }
        return true
    }
}

final class FakeFrameSetter: FrameSetting, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [(window: UInt32, frame: CGRect)] = []
    var failing: Set<UInt32> = []
    var calls: [(window: UInt32, frame: CGRect)] { lock.withLock { _calls } }
    func setFrame(_ frame: CGRect, window: UInt32, pid: Int32) -> Bool {
        lock.withLock { _calls.append((window, frame)) }
        return !failing.contains(window)
    }
}
