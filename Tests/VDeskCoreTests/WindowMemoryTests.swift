import Foundation
import Testing
@testable import VDeskCore

@Suite struct WindowMemoryTests {
    let excel = "com.microsoft.Excel"
    let word = "com.microsoft.Word"
    let t0 = Date(timeIntervalSince1970: 1_000)

    func placement(_ desktop: Int, x: Double = 0) -> DocumentPlacement {
        DocumentPlacement(desktop: DesktopRef(displayUUID: "D1", indexOnDisplay: desktop, globalNumber: desktop),
                          frame: Frame(x: x, y: 30, width: 800, height: 600),
                          displaySet: DisplaySet([DisplayInfo(uuid: "D1", name: "LS49")]))
    }
    func doc(_ name: String, _ placement: DocumentPlacement? = nil) -> ReadDocument {
        ReadDocument(name: name + ".xlsx", fullName: "https://x/" + name + ".xlsx", placement: placement)
    }
    func names(_ docs: [RememberedDocument]) -> [String] { docs.map(\.name) }
    func app(_ m: WindowMemory, _ id: String) -> AppMemory? { m.file.apps.first { $0.bundleID == id } }

    @Test func readingReplacesOpenList() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A"), doc("B")], now: t0)
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A")], now: t0)
        #expect(names(app(m, excel)!.open) == ["A.xlsx"])
    }

    @Test func readingKeepsDocumentWithoutMatchedWindow() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A", placement(3))], now: t0)
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A")], now: t0)
        #expect(app(m, excel)!.open.first?.placement == placement(3))
    }

    @Test func failedReadingKeepsPreviousOpenList() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A")], now: t0)
        let changed = m.applyReading(bundleID: excel, appName: "Excel", documents: nil, now: t0)
        #expect(!changed)
        #expect(names(app(m, excel)!.open) == ["A.xlsx"])
    }

    @Test func terminationMovesOpenToPending() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A"), doc("B")], now: t0)
        let quit = m.appTerminated(bundleID: excel)
        #expect(quit)
        let a = app(m, excel)!
        #expect(names(a.pending) == ["A.xlsx", "B.xlsx"])
        #expect(a.open.isEmpty)
        #expect(!a.notified)
    }

    @Test func terminationWithNothingOpenCreatesNoPending() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [], now: t0)
        let quit = m.appTerminated(bundleID: excel)
        #expect(!quit)
        #expect(m.pendingApps.isEmpty)
    }

    @Test func readingsDuringPendingDoNotTouchPending() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A")], now: t0)
        _ = m.appTerminated(bundleID: excel)
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("C")], now: t0)
        #expect(names(app(m, excel)!.pending) == ["A.xlsx"])
        #expect(names(app(m, excel)!.open) == ["C.xlsx"])
    }

    @Test func secondQuitMergesIntoPending() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A", placement(1))], now: t0)
        _ = m.appTerminated(bundleID: excel)
        _ = m.markNotified(bundleID: excel)
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A", placement(2)), doc("C")],
                           now: t0.addingTimeInterval(60))
        _ = m.appTerminated(bundleID: excel)
        let a = app(m, excel)!
        #expect(names(a.pending) == ["A.xlsx", "C.xlsx"])
        #expect(a.pending.first?.placement == placement(2))
        #expect(!a.notified)
    }

    @Test func startupTreatsMissingAppAsTerminated() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A")], now: t0)
        _ = m.applyReading(bundleID: word, appName: "Word", documents: [doc("W")], now: t0)
        let changed = m.reconcileAtStartup(running: [word: t0.addingTimeInterval(-60)])
        #expect(changed)
        #expect(names(app(m, excel)!.pending) == ["A.xlsx"])
        #expect(app(m, word)!.pending.isEmpty)
    }

    @Test func clearPendingRemovesOnlyThatApp() {
        var m = WindowMemory(file: .init())
        for id in [excel, word] {
            _ = m.applyReading(bundleID: id, appName: id, documents: [doc("A")], now: t0)
            _ = m.appTerminated(bundleID: id)
        }
        let cleared = m.clearPending(bundleID: excel)
        #expect(cleared)
        #expect(m.pendingApps.map(\.bundleID) == [word])
    }

    @Test func unchangedReadingReturnsFalse() {
        var m = WindowMemory(file: .init())
        let first = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A", placement(1))], now: t0)
        let second = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A", placement(1))],
                                    now: t0.addingTimeInterval(30))
        #expect(first)
        #expect(!second)
    }

    @Test func secondQuitKeepsPlacementWhenNewReadingHasNone() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A", placement(1))], now: t0)
        _ = m.appTerminated(bundleID: excel)
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A")], now: t0.addingTimeInterval(60))
        _ = m.appTerminated(bundleID: excel)
        #expect(app(m, excel)!.pending.first?.placement == placement(1))
    }

    @Test func readingDuringPendingInheritsPendingPlacement() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A", placement(1))], now: t0)
        _ = m.appTerminated(bundleID: excel)
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A")], now: t0.addingTimeInterval(60))
        #expect(app(m, excel)!.open.first?.placement == placement(1))
    }

    @Test func startupTreatsRelaunchedAppAsTerminated() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A")], now: t0)
        // Excel runs, but was started after A was last seen: it quit while VDeskLayout was not watching.
        let changed = m.reconcileAtStartup(running: [excel: t0.addingTimeInterval(120)])
        #expect(changed)
        #expect(names(app(m, excel)!.pending) == ["A.xlsx"])
    }

    @Test func startupKeepsAppThatRanAllAlong() {
        var m = WindowMemory(file: .init())
        _ = m.applyReading(bundleID: excel, appName: "Excel", documents: [doc("A")], now: t0)
        let changed = m.reconcileAtStartup(running: [excel: t0.addingTimeInterval(-3600)])
        #expect(!changed)
        #expect(app(m, excel)!.pending.isEmpty)
    }
}
