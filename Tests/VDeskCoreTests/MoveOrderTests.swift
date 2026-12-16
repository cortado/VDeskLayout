import Testing
@testable import VDeskCore

@Suite struct MoveOrderTests {
    func order(_ keys: [Character]) -> String {
        String(MoveOrder.interleave(Array(keys.enumerated()), key: { UInt64($0.element.asciiValue!) }).map(\.element))
    }

    @Test func interleaveAvoidsSameTargetTwiceInARow() { #expect(order(Array("AABB")) == "ABAB") }
    @Test func interleaveStartsWithBiggestGroup() { #expect(order(Array("ABBB")) == "BABB") }
    @Test func interleaveKeepsUnavoidableRepeatsLast() { #expect(order(Array("AAAB")) == "ABAA") }
    @Test func interleaveHandlesEmptyAndSingle() {
        #expect(order([]) == "")
        #expect(order(Array("A")) == "A")
    }
    @Test func interleaveKeepsOrderWithinTarget() {
        let items = [(1, 7), (2, 7), (3, 9), (4, 9)]
        #expect(MoveOrder.interleave(items, key: { UInt64($0.1) }).map(\.0) == [1, 3, 2, 4])
    }
}
