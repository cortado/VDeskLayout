import Foundation
import Testing
@testable import VDeskCore

/// Returns a fixed outcome and counts calls.
final class StubMover: WindowMoving, @unchecked Sendable {
    let outcome: MoveOutcome
    private(set) var calls = 0
    init(_ outcome: MoveOutcome) { self.outcome = outcome }
    func move(window: UInt32, to space: SpaceInfo) async -> MoveOutcome {
        calls += 1
        return outcome
    }
}

@Suite struct ChainedMoverTests {
    let space = SpaceInfo(id: 1, displayUUID: "D", indexOnDisplay: 1, globalNumber: 1)

    @Test func stopsAtFirstSuccess() async {
        let first = StubMover(.moved(.bridged)), second = StubMover(.moved(.drag))
        let outcome = await ChainedMover([first, second]).move(window: 1, to: space)
        #expect(outcome == .moved(.bridged))
        #expect(second.calls == 0)
    }

    @Test func fallsThrough() async {
        let outcome = await ChainedMover([StubMover(.failed("a")), StubMover(.moved(.drag))]).move(window: 1, to: space)
        #expect(outcome == .moved(.drag))
    }

    @Test func allFailJoinsReasons() async {
        let outcome = await ChainedMover([StubMover(.failed("a")), StubMover(.failed("b"))]).move(window: 1, to: space)
        #expect(outcome == .failed("a; b"))
    }
}
