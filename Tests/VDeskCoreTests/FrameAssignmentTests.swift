import Foundation
import Testing
@testable import VDeskCore

@Suite struct FrameAssignmentTests {
    let f1 = Frame(x: 0, y: 30, width: 1000, height: 800)
    let f2 = Frame(x: 2000, y: 30, width: 1200, height: 900)
    let desk = DesktopRef(displayUUID: "D1", indexOnDisplay: 1, globalNumber: 1)

    func entry(_ placements: [(UInt32, Frame?)]) -> LayoutEntry {
        LayoutEntry(bundleID: "a", appName: "A", desktop: desk,
                    windows: placements.map { WindowPlacement(windowID: $0.0, desktop: desk, frame: $0.1) })
    }
    func windows(_ ids: [UInt32]) -> [WindowInfo] { ids.map { WindowInfo(id: $0, pid: 1) } }

    @Test func assignFramesByKnownID() {
        let result = FrameAssignment.assign(entry: entry([(1, f1), (2, f2)]), windows: windows([2, 1]), mode: .perWindow)
        #expect(result == [1: f1, 2: f2])
    }
    @Test func assignSingleUnknownWindow() {
        #expect(FrameAssignment.assign(entry: entry([(1, f1)]), windows: windows([9]), mode: .perWindow) == [9: f1])
    }
    @Test func assignFramesOnlyFrontWhenManyUnknown() {
        let result = FrameAssignment.assign(entry: entry([(1, f1), (2, f2)]), windows: windows([8, 9]), mode: .perWindow)
        #expect(result == [8: f1])
    }
    @Test func assignSkipsMainFrameWhenKnownWindowUsedIt() {
        let result = FrameAssignment.assign(entry: entry([(1, f1), (2, f2)]), windows: windows([7, 1]), mode: .perWindow)
        #expect(result == [1: f1])
    }
    @Test func assignWholeAppFramesFrontOnly() {
        let result = FrameAssignment.assign(entry: entry([(1, f1), (2, f2)]), windows: windows([2, 1]), mode: .wholeApp)
        #expect(result == [2: f1])
    }
    @Test func assignNothingWithoutSavedFrames() {
        #expect(FrameAssignment.assign(entry: entry([(1, nil)]), windows: windows([1]), mode: .perWindow).isEmpty)
    }
    @Test func assignKnownIDEvenWhenFrontPlacementHasNoFrame() {
        let result = FrameAssignment.assign(entry: entry([(1, nil), (2, f2)]), windows: windows([1, 2]), mode: .perWindow)
        #expect(result == [2: f2])
    }
}
