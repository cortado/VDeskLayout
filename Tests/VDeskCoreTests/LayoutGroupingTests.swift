import Foundation
import Testing
@testable import VDeskCore

@Suite struct LayoutGroupingTests {
    let desk = DisplaySet([DisplayInfo(uuid: "D1", name: "LS49C95xU")])
    let laptop = DisplaySet([DisplayInfo(uuid: "B1", name: "Built-in")])

    func layout(_ name: String, _ set: DisplaySet) -> Layout {
        Layout(name: name, savedAt: Date(), displaySet: set, entries: [])
    }

    @Test func matchingFirstOthersAfter() {
        let groups = LayoutGrouping.group(
            [layout("Pult – admin", desk), layout("Bare MacBook", laptop), layout("Pult – kunde", desk), layout("Møterom", laptop)],
            current: desk)
        #expect(groups.matching.map(\.name) == ["Pult – admin", "Pult – kunde"])
        #expect(groups.other.map(\.name) == ["Bare MacBook", "Møterom"])
    }

    @Test func emptyCurrentSetPutsAllInOther() {
        let groups = LayoutGrouping.group([layout("A", desk), layout("B", laptop)], current: DisplaySet([]))
        #expect(groups.matching.isEmpty)
        #expect(groups.other.count == 2)
    }
}

@Suite struct LaunchPolicyTests {
    func plan(launching ids: [String]) -> ApplyPlan {
        let space = SpaceInfo(id: 1, displayUUID: "D", indexOnDisplay: 1, globalNumber: 1)
        let entries = ids.map {
            PlannedEntry(entry: LayoutEntry(bundleID: $0, appName: $0,
                                            desktop: DesktopRef(displayUUID: "D", indexOnDisplay: 1, globalNumber: 1)),
                         target: space)
        }
        return ApplyPlan(toMove: [], toLaunch: entries, unresolved: [])
    }

    @Test func askMeansShowDialog() { #expect(LaunchPolicy.ask.preselected(plan(launching: ["a"])) == nil) }
    @Test func alwaysSelectsAll() { #expect(LaunchPolicy.always.preselected(plan(launching: ["a", "b"])) == ["a", "b"]) }
    @Test func neverSelectsNone() { #expect(LaunchPolicy.never.preselected(plan(launching: ["a"])) == []) }
    @Test func askWithNothingToLaunchNeedsNoDialog() { #expect(LaunchPolicy.ask.preselected(plan(launching: [])) == []) }
}

@Suite struct MissionControlSettingsTests {
    @Test func missingValueMeansAutoRearrangeOn() { #expect(MissionControlSettings.autoRearrange(fromDockValue: nil)) }
    @Test func zeroMeansOff() { #expect(!MissionControlSettings.autoRearrange(fromDockValue: 0 as NSNumber)) }
    @Test func oneMeansOn() { #expect(MissionControlSettings.autoRearrange(fromDockValue: 1 as NSNumber)) }
}
