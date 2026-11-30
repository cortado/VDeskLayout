import Testing
@testable import VDeskCore

@Suite struct DesktopResolverTests {
    // Display "A" has desktops 1–3 (global 1–3), display "B" has 1–2 (global 4–5).
    let desktops: [SpaceInfo] = [
        SpaceInfo(id: 10, displayUUID: "A", indexOnDisplay: 1, globalNumber: 1),
        SpaceInfo(id: 11, displayUUID: "A", indexOnDisplay: 2, globalNumber: 2),
        SpaceInfo(id: 12, displayUUID: "A", indexOnDisplay: 3, globalNumber: 3),
        SpaceInfo(id: 20, displayUUID: "B", indexOnDisplay: 1, globalNumber: 4),
        SpaceInfo(id: 21, displayUUID: "B", indexOnDisplay: 2, globalNumber: 5),
    ]

    @Test func resolvesBySameDisplayAndIndex() {
        let ref = DesktopRef(displayUUID: "B", indexOnDisplay: 2, globalNumber: 9)
        #expect(DesktopResolver.resolve(ref, in: desktops)?.globalNumber == 5)
    }

    @Test func fallsBackToGlobalNumberWhenDisplayMissing() {
        let ref = DesktopRef(displayUUID: "X", indexOnDisplay: 1, globalNumber: 3)
        #expect(DesktopResolver.resolve(ref, in: desktops)?.id == 12)
    }

    @Test func displayUUIDMatchIsCaseInsensitive() {
        let ref = DesktopRef(displayUUID: "b", indexOnDisplay: 1, globalNumber: 99)
        #expect(DesktopResolver.resolve(ref, in: desktops)?.id == 20)
    }

    @Test func returnsNilWhenNeitherMatches() {
        let ref = DesktopRef(displayUUID: "X", indexOnDisplay: 1, globalNumber: 12)
        #expect(DesktopResolver.resolve(ref, in: desktops) == nil)
    }

    @Test func displaySetEqualityIgnoresOrderAndCase() {
        let a = DisplayInfo(uuid: "aaa-1", name: "Built-in")
        let b = DisplayInfo(uuid: "bbb-2", name: "LS49C95xU")
        let set1 = DisplaySet([a, b])
        let set2 = DisplaySet([DisplayInfo(uuid: "BBB-2", name: "x"), DisplayInfo(uuid: "AAA-1", name: "y")])
        #expect(set1.sameDisplays(as: set2))
        #expect(!set1.sameDisplays(as: DisplaySet([a])))
    }
}
