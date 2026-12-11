import CoreGraphics
import Foundation
import Testing
@testable import VDeskCore

@Suite struct SnapshotterTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func twoDisplays() -> FakeSpaces {
        let fake = FakeSpaces()
        fake.displaySet = DisplaySet([DisplayInfo(uuid: "A", name: "Built-in"), DisplayInfo(uuid: "B", name: "Projektor")])
        fake.allDesktops = [
            SpaceInfo(id: 11, displayUUID: "A", indexOnDisplay: 1, globalNumber: 1),
            SpaceInfo(id: 12, displayUUID: "A", indexOnDisplay: 2, globalNumber: 2),
            SpaceInfo(id: 21, displayUUID: "B", indexOnDisplay: 1, globalNumber: 3),
            SpaceInfo(id: 22, displayUUID: "B", indexOnDisplay: 2, globalNumber: 4),
        ]
        return fake
    }

    @Test func usesFrontWindowDesktop() {
        let fake = twoDisplays()
        fake.addApp(pid: 1, bundleID: "com.x", name: "X", windows: [(1, [22]), (2, [11])])
        let (layout, skipped) = Snapshotter.snapshot(name: "S", spaces: fake, now: now)
        #expect(skipped.isEmpty)
        #expect(layout.entries.map(\.desktop) == [DesktopRef(displayUUID: "B", indexOnDisplay: 2, globalNumber: 4)])
    }

    @Test func snapshotRecordsEachWindow() {
        let fake = twoDisplays()
        fake.addApp(pid: 1, bundleID: "com.x", name: "X", windows: [(1, [12]), (2, [22])])
        let entry = Snapshotter.snapshot(name: "S", spaces: fake, now: now).layout.entries[0]
        #expect(entry.windows == [
            WindowPlacement(windowID: 1, desktop: DesktopRef(displayUUID: "A", indexOnDisplay: 2, globalNumber: 2)),
            WindowPlacement(windowID: 2, desktop: DesktopRef(displayUUID: "B", indexOnDisplay: 2, globalNumber: 4)),
        ])
    }

    @Test func snapshotSkipsSpacelessAndStickyWindowsInPlacements() {
        let fake = twoDisplays()
        fake.addApp(pid: 1, bundleID: "com.x", name: "X", windows: [(1, []), (2, [11, 12]), (3, [21])])
        let entry = Snapshotter.snapshot(name: "S", spaces: fake, now: now).layout.entries[0]
        #expect(entry.windows.map(\.windowID) == [3])
    }

    @Test func snapshotRecordsWindowFrames() {
        let fake = twoDisplays()
        fake.addApp(pid: 1, bundleID: "com.x", name: "X", windows: [(1, [12])])
        fake.setFrame(ofWindow: 1, CGRect(x: 10, y: 20, width: 800, height: 600))
        let entry = Snapshotter.snapshot(name: "S", spaces: fake, now: now).layout.entries[0]
        #expect(entry.windows.first?.frame == Frame(x: 10, y: 20, width: 800, height: 600))
    }

    @Test func decodesPlacementWithoutFrame() throws {
        let json = #"{"windowID":7,"desktop":{"displayUUID":"A","indexOnDisplay":1,"globalNumber":1}}"#
        let placement = try JSONDecoder().decode(WindowPlacement.self, from: Data(json.utf8))
        #expect(placement.windowID == 7)
        #expect(placement.frame == nil)
    }

    @Test func decodesEntryWithoutWindows() throws {
        let json = #"{"bundleID":"com.x","appName":"X","desktop":{"displayUUID":"A","indexOnDisplay":1,"globalNumber":1}}"#
        let entry = try JSONDecoder().decode(LayoutEntry.self, from: Data(json.utf8))
        #expect(entry.windows.isEmpty)
    }

    @Test func ignoresSpacelessHelperWindowsInFront() {
        let fake = twoDisplays()
        fake.addApp(pid: 1, bundleID: "com.microsoft.teams2", name: "Teams", windows: [(1, []), (2, []), (3, [12])])
        let (layout, skipped) = Snapshotter.snapshot(name: "S", spaces: fake, now: now)
        #expect(skipped.isEmpty)
        #expect(layout.entries.first?.desktop.globalNumber == 2)
    }

    @Test func skipsAppWithoutWindows() {
        let fake = twoDisplays()
        fake.addApp(pid: 1, bundleID: "com.x", name: "X", windows: [])
        let (layout, skipped) = Snapshotter.snapshot(name: "S", spaces: fake, now: now)
        #expect(layout.entries.isEmpty)
        #expect(skipped == [SkippedApp(appName: "X", reason: .noWindow)])
    }

    @Test func skipsWindowWithoutSpace() {
        let fake = twoDisplays()
        fake.addApp(pid: 1, bundleID: "com.x", name: "X", windows: [(1, [])])
        #expect(Snapshotter.snapshot(name: "S", spaces: fake, now: now).skipped
            == [SkippedApp(appName: "X", reason: .notOnDesktop)])
    }

    @Test func skipsFullscreen() {
        let fake = twoDisplays()
        fake.fullscreen = [99]
        fake.addApp(pid: 1, bundleID: "com.x", name: "X", windows: [(1, [99])])
        #expect(Snapshotter.snapshot(name: "S", spaces: fake, now: now).skipped
            == [SkippedApp(appName: "X", reason: .fullscreen)])
    }

    @Test func skipsAllDesktops() {
        let fake = twoDisplays()
        fake.addApp(pid: 1, bundleID: "com.x", name: "X", windows: [(1, [11, 12, 21, 22])])
        #expect(Snapshotter.snapshot(name: "S", spaces: fake, now: now).skipped
            == [SkippedApp(appName: "X", reason: .allDesktops)])
    }

    @Test func recordsDisplaySetAndDate() {
        let fake = twoDisplays()
        let layout = Snapshotter.snapshot(name: "Møterom", spaces: fake, now: now).layout
        #expect(layout.displaySet == fake.currentDisplaySet())
        #expect(layout.savedAt == now)
        #expect(layout.name == "Møterom")
    }

    @Test func dedupesSameBundleID() {
        let fake = twoDisplays()
        fake.addApp(pid: 1, bundleID: "com.x", name: "X", windows: [(1, [11])])
        fake.addApp(pid: 2, bundleID: "com.x", name: "X", windows: [(2, [22])])
        let entries = Snapshotter.snapshot(name: "S", spaces: fake, now: now).layout.entries
        #expect(entries.count == 1)
        #expect(entries.first?.desktop.globalNumber == 1)
    }
}
