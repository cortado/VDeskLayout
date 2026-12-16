import Foundation
import Testing
@testable import VDeskCore

@Suite struct LayoutEngineTests {
    // Six desktops on display D1, space IDs 101...106.
    let fake = FakeSpaces(desktopCount: 6)

    func entry(_ bundleID: String, _ name: String, desktop: Int) -> LayoutEntry {
        LayoutEntry(bundleID: bundleID, appName: name,
                    desktop: DesktopRef(displayUUID: "D1", indexOnDisplay: desktop, globalNumber: desktop))
    }

    func layout(_ entries: [LayoutEntry]) -> Layout {
        Layout(name: "Pult", savedAt: Date(), displaySet: fake.displaySet, entries: entries)
    }

    func engine(mover: FakeMover, launcher: FakeLauncher, bound: Set<String> = []) -> LayoutEngine {
        LayoutEngine(spaces: fake, mover: mover, launcher: launcher, boundBundleIDs: { bound },
                     launchTimeout: .seconds(2), pollInterval: .milliseconds(50), launchSettle: .milliseconds(600))
    }

    @Test func planSplitsRunningAndMissing() {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101])])
        fake.addApp(pid: 2, bundleID: "b", name: "B", windows: [(2, [101])])
        let plan = engine(mover: FakeMover(spaces: fake), launcher: FakeLauncher(spaces: fake))
            .plan(layout([entry("a", "A", desktop: 2), entry("b", "B", desktop: 3), entry("c", "C", desktop: 4)]))
        #expect(plan.toMove.map(\.entry.bundleID) == ["a", "b"])
        #expect(plan.toLaunch.map(\.entry.bundleID) == ["c"])
        #expect(plan.toLaunch.first?.target.id == 104)
    }

    @Test func planReportsMissingDesktop() {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101])])
        let missing = LayoutEntry(bundleID: "a", appName: "A",
                                  desktop: DesktopRef(displayUUID: "X", indexOnDisplay: 12, globalNumber: 12))
        let plan = engine(mover: FakeMover(spaces: fake), launcher: FakeLauncher(spaces: fake)).plan(layout([missing]))
        #expect(plan.toMove.isEmpty && plan.toLaunch.isEmpty)
        #expect(plan.unresolved == [ApplyPlan.Unresolved(entry: missing, reason: "Skrivebord 12 finnes ikke (det er 6)")])
    }

    @Test func applyMovesAllWindowsOfApp() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101]), (2, [102]), (3, [106])])
        let mover = FakeMover(spaces: fake)
        let e = engine(mover: mover, launcher: FakeLauncher(spaces: fake))
        let summary = await e.apply(e.plan(layout([entry("a", "A", desktop: 3)])), launch: [])
        #expect(mover.calls.map(\.window).sorted() == [1, 2, 3])
        #expect(summary.results == [AppResult(appName: "A", launched: false, outcome: .ok)])
    }

    @Test func applySkipsWindowAlreadyOnTarget() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [103])])
        let mover = FakeMover(spaces: fake)
        let e = engine(mover: mover, launcher: FakeLauncher(spaces: fake))
        let summary = await e.apply(e.plan(layout([entry("a", "A", desktop: 3)])), launch: [])
        #expect(mover.calls.isEmpty)
        #expect(summary.results.first?.outcome == .ok)
    }

    @Test func applyIgnoresSpacelessAndStickyWindows() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, []), (2, [101, 102, 103]), (3, [101])])
        let mover = FakeMover(spaces: fake)
        let e = engine(mover: mover, launcher: FakeLauncher(spaces: fake))
        let summary = await e.apply(e.plan(layout([entry("a", "A", desktop: 3)])), launch: [])
        #expect(mover.calls.map(\.window) == [3])
        #expect(summary.results.first?.outcome == .ok)
    }

    @Test func applyMovesWindowsOfAllProcesses() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101])])
        fake.addApp(pid: 2, bundleID: "a", name: "A", windows: [(2, [102])])
        let mover = FakeMover(spaces: fake)
        let e = engine(mover: mover, launcher: FakeLauncher(spaces: fake))
        _ = await e.apply(e.plan(layout([entry("a", "A", desktop: 5)])), launch: [])
        #expect(mover.calls.map(\.window).sorted() == [1, 2])
    }

    @Test func applyReportsFirstFailureReason() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101]), (2, [101])])
        let mover = FakeMover(spaces: fake)
        mover.failing = [2]
        let e = engine(mover: mover, launcher: FakeLauncher(spaces: fake))
        let summary = await e.apply(e.plan(layout([entry("a", "A", desktop: 2)])), launch: [])
        #expect(summary.results.first?.outcome == .failed("stub-feil"))
    }

    @Test func applyLaunchesOnlySelected() async {
        let launcher = FakeLauncher(spaces: fake)
        launcher.behaviors["excel"] = .appear(pid: 9, name: "Excel", windows: [(9, [101])], after: .zero)
        let e = engine(mover: FakeMover(spaces: fake), launcher: launcher)
        let plan = e.plan(layout([entry("excel", "Excel", desktop: 4), entry("spotify", "Spotify", desktop: 6)]))
        let summary = await e.apply(plan, launch: ["excel"])
        #expect(launcher.launched == ["excel"])
        #expect(summary.results.map(\.appName) == ["Excel"])
        #expect(summary.results.first == AppResult(appName: "Excel", launched: true, outcome: .ok))
    }

    @Test func applyWaitsForLateWindow() async {
        let launcher = FakeLauncher(spaces: fake)
        launcher.behaviors["teams"] = .appear(pid: 7, name: "Teams", windows: [(70, []), (71, [101])], after: .milliseconds(500))
        let mover = FakeMover(spaces: fake)
        let e = engine(mover: mover, launcher: launcher)
        let summary = await e.apply(e.plan(layout([entry("teams", "Teams", desktop: 2)])), launch: ["teams"])
        #expect(summary.results.first == AppResult(appName: "Teams", launched: true, outcome: .ok))
        #expect(mover.calls.map(\.window) == [71])
    }

    @Test func applyWaitsForWindowsAfterSplash() async {
        let launcher = FakeLauncher(spaces: fake)
        launcher.behaviors["teams"] = .appear(pid: 7, name: "Teams", windows: [(70, [101])], after: .zero)
        let mover = FakeMover(spaces: fake)
        let e = engine(mover: mover, launcher: launcher)
        let spaces = fake
        Task {  // the real main window shows up after the splash
            try? await Task.sleep(for: .milliseconds(300))
            spaces.addApp(pid: 8, bundleID: "teams", name: "Teams", windows: [(71, [101])])
        }
        let summary = await e.apply(e.plan(layout([entry("teams", "Teams", desktop: 2)])), launch: ["teams"])
        #expect(summary.results.first?.outcome == .ok)
        #expect(fake.spaces(ofWindow: 70) == [102])
        #expect(fake.spaces(ofWindow: 71) == [102])
    }

    @Test func applyNeverMovesFullscreenWindows() async {
        fake.fullscreen = [999]
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [999]), (2, [101])])
        let mover = FakeMover(spaces: fake)
        let e = engine(mover: mover, launcher: FakeLauncher(spaces: fake))
        _ = await e.apply(e.plan(layout([entry("a", "A", desktop: 3)])), launch: [])
        #expect(mover.calls.map(\.window) == [2])
        #expect(fake.spaces(ofWindow: 1) == [999])
    }

    @Test func applyTimesOutWithoutWindow() async {
        let launcher = FakeLauncher(spaces: fake)
        launcher.behaviors["x"] = .appear(pid: 7, name: "X", windows: [(70, [])], after: .zero)
        let e = engine(mover: FakeMover(spaces: fake), launcher: launcher)
        let summary = await e.apply(e.plan(layout([entry("x", "X", desktop: 2)])), launch: ["x"])
        #expect(summary.results.first?.outcome == .failed("Fant ikke vindu etter oppstart"))
    }

    @Test func applyContinuesWhenLaunchFails() async {
        fake.addApp(pid: 2, bundleID: "b", name: "B", windows: [(2, [101])])
        let launcher = FakeLauncher(spaces: fake)
        launcher.behaviors["a"] = .fail
        let e = engine(mover: FakeMover(spaces: fake), launcher: launcher)
        let summary = await e.apply(e.plan(layout([entry("a", "A", desktop: 2), entry("b", "B", desktop: 3)])), launch: ["a"])
        #expect(summary.results.contains(AppResult(appName: "A", launched: false, outcome: .failed("Kunne ikke starte appen"))))
        #expect(summary.results.contains(AppResult(appName: "B", launched: false, outcome: .ok)))
        #expect(fake.spaces(ofWindow: 2) == [103])
    }

    @Test func applyNeverTouchesAppsOutsideLayout() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101])])
        fake.addApp(pid: 2, bundleID: "other", name: "Other", windows: [(2, [101])])
        let mover = FakeMover(spaces: fake)
        let e = engine(mover: mover, launcher: FakeLauncher(spaces: fake))
        _ = await e.apply(e.plan(layout([entry("a", "A", desktop: 2)])), launch: [])
        #expect(!mover.calls.contains { $0.window == 2 })
        #expect(fake.spaces(ofWindow: 2) == [101])
    }

    @Test func applyWarnsAboutDockBindings() async {
        fake.addApp(pid: 1, bundleID: "com.microsoft.teams2", name: "Microsoft Teams", windows: [(1, [101])])
        let e = engine(mover: FakeMover(spaces: fake), launcher: FakeLauncher(spaces: fake), bound: ["com.microsoft.teams2"])
        let summary = await e.apply(e.plan(layout([entry("com.microsoft.Teams2", "Microsoft Teams", desktop: 2)])), launch: [])
        #expect(summary.dockBindingWarnings == ["Microsoft Teams"])
    }

    func placement(_ window: UInt32, _ desktop: Int) -> WindowPlacement {
        WindowPlacement(windowID: window, desktop: DesktopRef(displayUUID: "D1", indexOnDisplay: desktop, globalNumber: desktop))
    }

    @Test func applyRestoresKnownWindowsIndividually() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [106]), (2, [106])])
        var e1 = entry("a", "A", desktop: 2)
        e1.windows = [placement(1, 2), placement(2, 4)]
        let e = engine(mover: FakeMover(spaces: fake), launcher: FakeLauncher(spaces: fake))
        _ = await e.apply(e.plan(layout([e1])), launch: [])
        #expect(fake.spaces(ofWindow: 1) == [102])
        #expect(fake.spaces(ofWindow: 2) == [104])
    }

    @Test func applyWholeAppModeIgnoresWindowPlacements() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [106]), (2, [106])])
        var e1 = entry("a", "A", desktop: 2)
        e1.windows = [placement(1, 2), placement(2, 4)]
        let e = engine(mover: FakeMover(spaces: fake), launcher: FakeLauncher(spaces: fake))
        _ = await e.apply(e.plan(layout([e1])), launch: [], mode: .wholeApp)
        #expect(fake.spaces(ofWindow: 1) == [102])
        #expect(fake.spaces(ofWindow: 2) == [102])
    }

    @Test func applySendsUnknownWindowsToMainDesktop() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [106]), (3, [106])])
        var e1 = entry("a", "A", desktop: 2)
        e1.windows = [placement(1, 4)]
        let e = engine(mover: FakeMover(spaces: fake), launcher: FakeLauncher(spaces: fake))
        _ = await e.apply(e.plan(layout([e1])), launch: [])
        #expect(fake.spaces(ofWindow: 1) == [104])
        #expect(fake.spaces(ofWindow: 3) == [102])
    }

    @Test func applyFallsBackWhenWindowDesktopMissing() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [106])])
        var e1 = entry("a", "A", desktop: 2)
        e1.windows = [WindowPlacement(windowID: 1, desktop: DesktopRef(displayUUID: "X", indexOnDisplay: 12, globalNumber: 12))]
        let e = engine(mover: FakeMover(spaces: fake), launcher: FakeLauncher(spaces: fake))
        _ = await e.apply(e.plan(layout([e1])), launch: [])
        #expect(fake.spaces(ofWindow: 1) == [102])
    }

    @Test func appWithoutMovableWindowsIsSkippedNotMoved() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [])])  // minimized only
        let e = engine(mover: FakeMover(spaces: fake), launcher: FakeLauncher(spaces: fake))
        let summary = await e.apply(e.plan(layout([entry("a", "A", desktop: 2)])), launch: [])
        #expect(summary.results.first?.outcome == .skipped("Ingen synlige vinduer (minimert eller skjult)"))
        #expect(summary.headline == "0 flyttet, 0 startet, 0 feilet, 1 hoppet over")
    }

    @Test func headlineCounts() {
        let summary = ApplySummary(
            results: [AppResult(appName: "A", launched: false, outcome: .ok),
                      AppResult(appName: "B", launched: true, outcome: .ok),
                      AppResult(appName: "C", launched: false, outcome: .failed("x"))],
            unresolved: [], dockBindingWarnings: [])
        #expect(summary.headline == "2 flyttet, 1 startet, 1 feilet")
    }

    @Test func headlineCountsUnresolvedAsFailed() {
        let unresolved = ApplyPlan.Unresolved(entry: entry("a", "A", desktop: 9), reason: "Skrivebord 9 finnes ikke (det er 6)")
        let summary = ApplySummary(results: [AppResult(appName: "B", launched: false, outcome: .ok)],
                                   unresolved: [unresolved], dockBindingWarnings: [])
        #expect(summary.headline == "1 flyttet, 0 startet, 1 feilet")
    }

    // MARK: - Frames

    let saved = Frame(x: 100, y: 30, width: 1600, height: 1000)

    func framedEntry(_ bundleID: String, desktop: Int, windowID: UInt32) -> LayoutEntry {
        let ref = DesktopRef(displayUUID: "D1", indexOnDisplay: desktop, globalNumber: desktop)
        return LayoutEntry(bundleID: bundleID, appName: bundleID.uppercased(), desktop: ref,
                           windows: [WindowPlacement(windowID: windowID, desktop: ref, frame: saved)])
    }

    func framingEngine(_ frames: FrameSetting?, reason: String = "slått av i Innstillinger",
                       launcher: FakeLauncher? = nil) -> LayoutEngine {
        LayoutEngine(spaces: fake, mover: FakeMover(spaces: fake), launcher: launcher ?? FakeLauncher(spaces: fake),
                     boundBundleIDs: { [] }, launchTimeout: .seconds(2), pollInterval: .milliseconds(50),
                     launchSettle: .milliseconds(300), frames: frames, framesOffReason: reason)
    }

    @Test func applySetsSavedFrameAfterMove() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101])])
        let frames = FakeFrameSetter()
        let e = framingEngine(frames)
        let summary = await e.apply(e.plan(layout([framedEntry("a", desktop: 3, windowID: 1)])), launch: [])
        #expect(frames.calls.map(\.window) == [1])
        #expect(frames.calls.first?.frame == saved.rect)
        #expect(summary.framedCount == 1)
        #expect(summary.frameNote == nil)
    }

    @Test func applySkipsFramesOnOtherDisplays() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101])])
        let frames = FakeFrameSetter()
        let e = framingEngine(frames)
        var other = layout([framedEntry("a", desktop: 3, windowID: 1)])
        other.displaySet = DisplaySet([DisplayInfo(uuid: "OTHER", name: "Projektor")])
        let summary = await e.apply(e.plan(other), launch: [])
        #expect(frames.calls.isEmpty)
        #expect(summary.frameNote == "annen skjerm")
        #expect(summary.results.first?.outcome == .ok)
    }

    @Test func applyWithoutSetterReportsReason() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101])])
        let e = framingEngine(nil, reason: "mangler Tilgjengelighet")
        let summary = await e.apply(e.plan(layout([framedEntry("a", desktop: 3, windowID: 1)])), launch: [])
        #expect(summary.frameNote == "mangler Tilgjengelighet")
        #expect(summary.framedCount == 0)
    }

    @Test func applyWithoutSavedFramesSetsNothing() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101])])
        let frames = FakeFrameSetter()
        let e = framingEngine(frames)
        let summary = await e.apply(e.plan(layout([entry("a", "A", desktop: 3)])), launch: [])
        #expect(frames.calls.isEmpty)
        #expect(summary.frameNote == nil)
        #expect(summary.framedCount == 0)
    }

    @Test func applyFramesLaunchedSingleWindowApp() async {
        let launcher = FakeLauncher(spaces: fake)
        launcher.behaviors["a"] = .appear(pid: 5, name: "A", windows: [(50, [101])], after: .milliseconds(50))
        let frames = FakeFrameSetter()
        let e = framingEngine(frames, launcher: launcher)
        let summary = await e.apply(e.plan(layout([framedEntry("a", desktop: 3, windowID: 1)])), launch: ["a"])
        #expect(frames.calls.map(\.window) == [50])
        #expect(summary.framedCount == 1)
    }

    @Test func applyCountsOnlySuccessfulFrames() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101])])
        let frames = FakeFrameSetter()
        frames.failing = [1]
        let e = framingEngine(frames)
        let summary = await e.apply(e.plan(layout([framedEntry("a", desktop: 3, windowID: 1)])), launch: [])
        #expect(summary.framedCount == 0)
        #expect(summary.results.first?.outcome == .ok)
        #expect(summary.frameNote == "fant ikke vinduene")
    }

    @Test func applyFramesWindowAlreadyOnTarget() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [103])])
        let frames = FakeFrameSetter()
        let e = framingEngine(frames)
        let summary = await e.apply(e.plan(layout([framedEntry("a", desktop: 3, windowID: 1)])), launch: [])
        #expect(frames.calls.map(\.window) == [1])
        #expect(summary.framedCount == 1)
    }

    @Test func applyFinishesMoverOnce() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101])])
        let mover = FakeMover(spaces: fake)
        let e = engine(mover: mover, launcher: FakeLauncher(spaces: fake))
        _ = await e.apply(e.plan(layout([entry("a", "A", desktop: 3)])), launch: [])
        #expect(mover.finishCount == 1)
    }

    @Test func applyInterleavesMovesAcrossApps() async {
        fake.addApp(pid: 1, bundleID: "a", name: "A", windows: [(1, [101]), (2, [101])])
        fake.addApp(pid: 2, bundleID: "b", name: "B", windows: [(3, [101]), (4, [101])])
        let mover = FakeMover(spaces: fake)
        mover.failing = [4]
        let e = engine(mover: mover, launcher: FakeLauncher(spaces: fake))
        let summary = await e.apply(e.plan(layout([entry("a", "A", desktop: 3), entry("b", "B", desktop: 4)])),
                                    launch: [], mode: .wholeApp)
        #expect(mover.calls.map(\.space) == [103, 104, 103, 104])
        #expect(summary.results.map(\.appName) == ["A", "B"])
        #expect(summary.results[0].outcome == .ok)
        #expect(summary.results[1].outcome == .failed("stub-feil"))
    }
}
