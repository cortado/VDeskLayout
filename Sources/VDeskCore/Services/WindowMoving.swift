import Foundation

public enum MoveMethod: String, Codable, Sendable {
    case bridged, dock, drag
}

public enum MoveOutcome: Equatable, Sendable {
    case moved(MoveMethod)
    case failed(String)
}

public protocol WindowMoving: Sendable {
    func move(window: UInt32, to space: SpaceInfo) async -> MoveOutcome
    /// Called once after a layout's moves, e.g. to take the user back to the desktop they started on.
    func finish() async
}

public extension WindowMoving {
    func finish() async {}
}

/// Moves with SkyLight's bridged operation; checks the WindowServer for up to 1.5 s.
public struct BridgedMover: WindowMoving {
    private let spaces: SpaceQuerying

    public init(spaces: SpaceQuerying) { self.spaces = spaces }

    public func move(window: UInt32, to space: SpaceInfo) async -> MoveOutcome {
        guard SkyLightBridge.bridgedMoveAvailable else {
            return .failed("Bridged-flytting finnes ikke i denne macOS-versjonen")
        }
        SkyLightBridge.bridgedMove(windowIDs: [window], toSpace: space.id)
        let deadline = Date().addingTimeInterval(1.5)
        repeat {
            if spaces.spaces(ofWindow: window).contains(space.id) { return .moved(.bridged) }
            try? await Task.sleep(for: .milliseconds(30))
        } while Date() < deadline
        return spaces.spaces(ofWindow: window).contains(space.id)
            ? .moved(.bridged)
            : .failed("Bridged-flytting ble ikke utført")
    }
}
