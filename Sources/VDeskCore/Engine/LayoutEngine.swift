import Foundation

/// How windows of an app are placed when a layout is applied (a user setting).
public enum WindowMode: String, Codable, CaseIterable, Sendable {
    /// Each known window back to its own desktop; unknown windows to the app's main desktop.
    case perWindow
    /// All windows of the app to the app's main desktop.
    case wholeApp
}

public struct PlannedEntry: Hashable, Sendable {
    public var entry: LayoutEntry
    /// The app's main desktop; windows without their own target go here.
    public var target: SpaceInfo
    /// Known windows whose own desktop exists now.
    public var windowTargets: [UInt32: SpaceInfo] = [:]
}

public struct ApplyPlan: Sendable {
    public struct Unresolved: Hashable, Sendable {
        public var entry: LayoutEntry
        public var reason: String
    }

    /// Apps that are running now.
    public var toMove: [PlannedEntry]
    /// Apps that are not running; shown in the launch confirmation.
    public var toLaunch: [PlannedEntry]
    /// Entries whose desktop does not exist on the current displays.
    public var unresolved: [Unresolved]
    /// The layout was saved on the displays connected now; only then are saved frames used.
    public var sameDisplays: Bool = true
}

public struct AppResult: Hashable, Sendable {
    public enum Outcome: Hashable, Sendable {
        case ok
        case failed(String)
        case skipped(String)
    }

    public var appName: String
    public var launched: Bool
    public var outcome: Outcome

    public init(appName: String, launched: Bool, outcome: Outcome) {
        self.appName = appName
        self.launched = launched
        self.outcome = outcome
    }
}

public struct ApplySummary: Sendable {
    public var results: [AppResult]
    public var unresolved: [ApplyPlan.Unresolved]
    public var dockBindingWarnings: [String]
    /// Windows that got their saved position and size.
    public var framedCount: Int
    /// Why no frames were set although the layout has them ("annen skjerm", "mangler Tilgjengelighet", ...).
    public var frameNote: String?

    public init(results: [AppResult], unresolved: [ApplyPlan.Unresolved], dockBindingWarnings: [String],
                framedCount: Int = 0, frameNote: String? = nil) {
        self.results = results
        self.unresolved = unresolved
        self.dockBindingWarnings = dockBindingWarnings
        self.framedCount = framedCount
        self.frameNote = frameNote
    }

    /// "14 flyttet, 2 startet, 1 feilet" (+ ", 1 hoppet over" when any). Unresolved entries count as failed.
    public var headline: String {
        let ok = results.filter { $0.outcome == .ok }.count
        let launched = results.filter { $0.launched && $0.outcome == .ok }.count
        let skipped = results.filter { if case .skipped = $0.outcome { true } else { false } }.count
        let failed = results.count - ok - skipped + unresolved.count
        let base = "\(ok) flyttet, \(launched) startet, \(failed) feilet"
        return skipped > 0 ? base + ", \(skipped) hoppet over" : base
    }
}

/// Plans and applies a layout. Only apps in the layout are ever touched.
public struct LayoutEngine: Sendable {
    private let spaces: SpaceQuerying
    private let mover: WindowMoving
    private let launcher: AppLaunching
    private let boundBundleIDs: @Sendable () -> Set<String>
    private let launchTimeout: Duration
    private let pollInterval: Duration
    private let launchSettle: Duration
    private let frames: FrameSetting?
    private let framesOffReason: String

    /// `frames`: sets saved window frames (needs Accessibility); nil = frames are not set, for `framesOffReason`.
    public init(spaces: SpaceQuerying, mover: WindowMoving, launcher: AppLaunching,
                boundBundleIDs: @escaping @Sendable () -> Set<String> = DockBindings.boundBundleIDs,
                launchTimeout: Duration = .seconds(20), pollInterval: Duration = .milliseconds(250),
                launchSettle: Duration = .seconds(3), frames: FrameSetting? = nil,
                framesOffReason: String = "slått av i Innstillinger") {
        self.frames = frames
        self.framesOffReason = framesOffReason
        self.spaces = spaces
        self.mover = mover
        self.launcher = launcher
        self.boundBundleIDs = boundBundleIDs
        self.launchTimeout = launchTimeout
        self.pollInterval = pollInterval
        self.launchSettle = launchSettle
    }

    public func plan(_ layout: Layout) -> ApplyPlan {
        let desktops = spaces.desktops()
        let running = Set(spaces.regularApps().map { $0.bundleID.lowercased() })
        var plan = ApplyPlan(toMove: [], toLaunch: [], unresolved: [],
                             sameDisplays: layout.displaySet.sameDisplays(as: spaces.currentDisplaySet()))
        for entry in layout.entries {
            guard let target = DesktopResolver.resolve(entry.desktop, in: desktops) else {
                plan.unresolved.append(.init(
                    entry: entry,
                    reason: "Skrivebord \(entry.desktop.globalNumber) finnes ikke (det er \(desktops.count))"))
                continue
            }
            var planned = PlannedEntry(entry: entry, target: target)
            for placement in entry.windows {
                if let own = DesktopResolver.resolve(placement.desktop, in: desktops) {
                    planned.windowTargets[placement.windowID] = own
                }
            }
            if running.contains(entry.bundleID.lowercased()) {
                plan.toMove.append(planned)
            } else {
                plan.toLaunch.append(planned)
            }
        }
        return plan
    }

    /// `selected`: bundle IDs from `plan.toLaunch` the user kept checked. Apps run one at a time
    /// so the drag fallback never overlaps.
    public func apply(_ plan: ApplyPlan, launch selected: Set<String>, mode: WindowMode = .perWindow) async -> ApplySummary {
        var results: [AppResult] = []
        var framed = 0
        let setter = plan.sameDisplays ? frames : nil
        // Running apps: all their moves in one interleaved run (fewer visible desktop switches), then frames.
        let current = plan.toMove.map { movableWindows(of: $0.entry.bundleID) }
        var moves: [(app: Int, window: UInt32, target: SpaceInfo)] = []
        for (index, planned) in plan.toMove.enumerated() {
            for (window, space) in current[index] {
                let target = targetFor(window, planned, mode)
                if space != target.id { moves.append((index, window.id, target)) }
            }
        }
        var failures: [Int: String] = [:]
        for move in MoveOrder.interleave(moves, key: { $0.target.id }) {
            if case .failed(let reason) = await mover.move(window: move.window, to: move.target), failures[move.app] == nil {
                failures[move.app] = reason
            }
        }
        for (index, planned) in plan.toMove.enumerated() {
            guard !current[index].isEmpty else {
                results.append(AppResult(appName: planned.entry.appName, launched: false,
                                         outcome: .skipped("Ingen synlige vinduer (minimert eller skjult)")))
                continue
            }
            framed += setFrames(planned, windows: current[index], mode: mode, frames: setter)
            results.append(AppResult(appName: planned.entry.appName, launched: false,
                                     outcome: failures[index].map { .failed($0) } ?? .ok))
        }
        for planned in plan.toLaunch where selected.contains(planned.entry.bundleID) {
            let (result, count) = await launchAndMove(planned, mode: mode, frames: setter)
            results.append(result)
            framed += count
        }

        await mover.finish()

        let bound = boundBundleIDs()
        let touched = plan.toMove + plan.toLaunch.filter { selected.contains($0.entry.bundleID) }
        let warnings = touched.filter { bound.contains($0.entry.bundleID.lowercased()) }.map(\.entry.appName)
        let hasFrames = touched.contains { $0.entry.windows.contains { $0.frame != nil } }
        let note: String? = !hasFrames ? nil
            : !plan.sameDisplays ? "annen skjerm"
            : frames == nil ? framesOffReason
            : framed == 0 ? "fant ikke vinduene"
            : nil
        return ApplySummary(results: results, unresolved: plan.unresolved, dockBindingWarnings: warnings,
                            framedCount: framed, frameNote: note)
    }

    // MARK: - Helpers

    private func launchAndMove(_ planned: PlannedEntry, mode: WindowMode, frames: FrameSetting?) async -> (AppResult, Int) {
        let name = planned.entry.appName
        do {
            try await launcher.launch(bundleID: planned.entry.bundleID)
        } catch {
            return (AppResult(appName: name, launched: false, outcome: .failed("Kunne ikke starte appen")), 0)
        }
        let clock = ContinuousClock()
        let deadline = clock.now + launchTimeout
        while movableWindows(of: planned.entry.bundleID).isEmpty {
            guard clock.now < deadline else {
                return (AppResult(appName: name, launched: true, outcome: .failed("Fant ikke vindu etter oppstart")), 0)
            }
            try? await Task.sleep(for: pollInterval)
        }
        // The first window may be a splash screen, and apps may restore several windows one by one:
        // wait until the set of windows has stayed the same for `launchSettle`.
        var lastIDs = Set(movableWindows(of: planned.entry.bundleID).map(\.window.id))
        var stableSince = clock.now
        while clock.now - stableSince < launchSettle, clock.now < deadline + launchSettle {
            try? await Task.sleep(for: pollInterval)
            let ids = Set(movableWindows(of: planned.entry.bundleID).map(\.window.id))
            if ids != lastIDs {
                lastIDs = ids
                stableSince = clock.now
            }
        }
        let (outcome, framed) = await moveApp(planned, mode: mode, frames: frames)
        return (AppResult(appName: name, launched: true, outcome: outcome), framed)
    }

    /// Windows on exactly one normal desktop. Space-less windows (hidden helpers, minimized),
    /// windows on all desktops and full-screen windows are left alone.
    private func movableWindows(of bundleID: String) -> [(window: WindowInfo, space: UInt64)] {
        let desktopIDs = Set(spaces.desktops().map(\.id))
        return spaces.regularApps()
            .filter { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
            .flatMap { spaces.windows(pid: $0.pid) }
            .compactMap { window in
                let on = spaces.spaces(ofWindow: window.id)
                return on.count == 1 && desktopIDs.contains(on[0]) ? (window, on[0]) : nil
            }
    }

    /// Known windows go to their own desktop, the rest to the app's main desktop.
    /// Then, if `frames` is given, sets saved frames (see `FrameAssignment`). Returns how many were framed.
    private func moveApp(_ planned: PlannedEntry, mode: WindowMode, frames: FrameSetting?) async -> (AppResult.Outcome, Int) {
        let windows = movableWindows(of: planned.entry.bundleID)
        guard !windows.isEmpty else { return (.skipped("Ingen synlige vinduer (minimert eller skjult)"), 0) }
        var firstFailure: String?
        for (window, space) in windows {
            let target = targetFor(window, planned, mode)
            guard space != target.id else { continue }
            if case .failed(let reason) = await mover.move(window: window.id, to: target), firstFailure == nil {
                firstFailure = reason
            }
        }
        return (firstFailure.map { .failed($0) } ?? .ok, setFrames(planned, windows: windows, mode: mode, frames: frames))
    }

    private func targetFor(_ window: WindowInfo, _ planned: PlannedEntry, _ mode: WindowMode) -> SpaceInfo {
        mode == .perWindow ? (planned.windowTargets[window.id] ?? planned.target) : planned.target
    }

    /// Sets saved frames (see `FrameAssignment`); returns how many windows were framed.
    private func setFrames(_ planned: PlannedEntry, windows: [(window: WindowInfo, space: UInt64)],
                           mode: WindowMode, frames: FrameSetting?) -> Int {
        guard let frames else { return 0 }
        let assigned = FrameAssignment.assign(entry: planned.entry, windows: windows.map(\.window), mode: mode)
        var framed = 0
        for (window, _) in windows {
            if let frame = assigned[window.id], frames.setFrame(frame.rect, window: window.id, pid: window.pid) {
                framed += 1
            }
        }
        return framed
    }
}
