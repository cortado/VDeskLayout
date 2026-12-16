import CoreGraphics
import Foundation
import Testing
@testable import VDeskCore

@Suite struct WindowRestorerTests {
    let excel = "com.microsoft.Excel"
    let pid: Int32 = 42
    let frame = Frame(x: 2269, y: 44, width: 2423, height: 1351)

    struct Rig {
        let spaces: FakeSpaces
        let windows: FakeWindowReader
        let opener: FakeOpener
        let frames: FakeFrameSetter
        let mover: FakeMover
        func restorer(timeout: Duration = .seconds(2), canReadWindows: Bool = true) -> WindowRestorer {
            WindowRestorer(spaces: spaces, windows: windows, opener: opener, frames: frames, mover: mover,
                           launchTimeout: timeout, canReadWindows: { canReadWindows })
        }
    }

    func rig(appRunning: Bool = true) -> Rig {
        let spaces = FakeSpaces()
        if appRunning { spaces.addApp(pid: pid, bundleID: excel, name: "Excel", windows: []) }
        let windows = FakeWindowReader()
        return Rig(spaces: spaces, windows: windows,
                   opener: FakeOpener(spaces: spaces, windows: windows, pid: pid, bundleID: excel),
                   frames: FakeFrameSetter(), mover: FakeMover(spaces: spaces))
    }

    func doc(_ name: String, desktop: Int? = 6, displays: DisplaySet? = nil, rig: Rig) -> RememberedDocument {
        let placement = desktop.map {
            DocumentPlacement(desktop: DesktopRef(displayUUID: "D1", indexOnDisplay: $0, globalNumber: $0), frame: frame,
                              displaySet: displays ?? rig.spaces.displaySet)
        }
        return RememberedDocument(bundleID: excel, name: name + ".xlsx", fullName: "https://x/\(name).xlsx",
                                  placement: placement, lastSeen: Date())
    }

    @Test func restoreOpensMovesAndFramesClosedDocument() async {
        let r = rig()
        let results = await r.restorer().restore([doc("A", rig: r)], bundleID: excel)
        #expect(results == [RestoreResult(name: "A.xlsx", outcome: .restored)])
        #expect(r.opener.opened == ["https://x/A.xlsx"])
        #expect(r.mover.calls.map(\.space) == [r.spaces.desktop(6).id])
        #expect(r.frames.calls.map(\.frame) == [frame.rect])
    }

    @Test func restoreFinishesMoverOnce() async {
        let r = rig()
        _ = await r.restorer().restore([doc("A", rig: r), doc("B", rig: r)], bundleID: excel)
        #expect(r.mover.finishCount == 1)
    }

    @Test func restoreDoesNotReopenAlreadyOpenDocument() async {
        let r = rig()
        r.windows.set(pid, [OfficeWindow(id: 7, title: "A", frame: .zero)])
        r.spaces.setSpaces(ofWindow: 7, [r.spaces.desktop(2).id])
        let results = await r.restorer().restore([doc("A", rig: r)], bundleID: excel)
        #expect(r.opener.opened.isEmpty)
        #expect(r.mover.calls.map(\.window) == [7])
        #expect(r.frames.calls.map(\.window) == [7])
        #expect(results.first?.outcome == .restored)
    }

    @Test func restoreSkipsFrameOnOtherDisplays() async {
        let r = rig()
        let other = DisplaySet([DisplayInfo(uuid: "OTHER", name: "SAMSUNG")])
        let results = await r.restorer().restore([doc("A", displays: other, rig: r)], bundleID: excel)
        #expect(r.frames.calls.isEmpty)
        #expect(r.mover.calls.count == 1)
        #expect(results.first?.outcome == .openedOnly("annen skjerm – størrelse ikke satt"))
    }

    @Test func restoreReportsMissingDesktop() async {
        let r = rig()
        let results = await r.restorer().restore([doc("A", desktop: 9, rig: r)], bundleID: excel)
        #expect(results.first?.outcome == .openedOnly("skrivebord 9 finnes ikke"))
        #expect(r.mover.calls.isEmpty)
    }

    @Test func restoreTimesOutWhenWindowNeverAppears() async {
        let r = rig()
        r.opener.never = true
        let results = await r.restorer(timeout: .milliseconds(200)).restore([doc("A", rig: r)], bundleID: excel)
        #expect(results.first?.outcome == .failed("Åpnet ikke innen 30 s"))
    }

    @Test func restoreOpensDocumentWithoutPlacement() async {
        let r = rig()
        let results = await r.restorer().restore([doc("A", desktop: nil, rig: r)], bundleID: excel)
        #expect(r.opener.opened.count == 1)
        #expect(results.first?.outcome == .openedOnly("ingen kjent plassering"))
    }

    @Test func restoreLaunchesAppThatIsNotRunning() async {
        let r = rig(appRunning: false)
        r.opener.delay = .milliseconds(100)
        let results = await r.restorer().restore([doc("A", rig: r)], bundleID: excel)
        #expect(results.first?.outcome == .restored)
    }

    @Test func restoreDoesNotTakeOtherDocumentsWindowAsAlreadyOpen() async {
        let r = rig()
        // "Plan - Kopi" is open; "Plan.xlsx" is not, so it must be opened, not mistaken for the copy.
        r.windows.set(pid, [OfficeWindow(id: 7, title: "Plan - Kopi", frame: .zero)])
        r.spaces.setSpaces(ofWindow: 7, [r.spaces.desktop(2).id])
        let results = await r.restorer().restore([doc("Plan", rig: r)], bundleID: excel)
        #expect(r.opener.opened == ["https://x/Plan.xlsx"])
        #expect(!r.mover.calls.contains { $0.window == 7 })
        #expect(results.first?.outcome == .restored)
    }

    @Test func restoreWithoutAccessibilityOpensWithoutWaiting() async {
        let r = rig()
        r.opener.never = true
        let clock = ContinuousClock()
        let start = clock.now
        let results = await r.restorer(timeout: .seconds(5), canReadWindows: false)
            .restore([doc("A", rig: r), doc("B", rig: r)], bundleID: excel)
        #expect(clock.now - start < .seconds(1))
        #expect(r.opener.opened.count == 2)
        #expect(results.map(\.outcome) == [.openedOnly("mangler Tilgjengelighet"), .openedOnly("mangler Tilgjengelighet")])
    }
}
