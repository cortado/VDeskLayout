import Foundation

/// Decides which current window gets which saved frame (spec 2026-12-11). Never guesses among several
/// unknown windows: only the front window may take the app's main frame.
public enum FrameAssignment {
    /// `windows`: the app's current movable windows, front to back.
    public static func assign(entry: LayoutEntry, windows: [WindowInfo], mode: WindowMode) -> [UInt32: Frame] {
        guard let front = windows.first else { return [:] }
        let mainFrame = entry.windows.first?.frame
        if mode == .wholeApp { return mainFrame.map { [front.id: $0] } ?? [:] }

        var result: [UInt32: Frame] = [:]
        let saved = Dictionary(entry.windows.compactMap { p in p.frame.map { (p.windowID, $0) } },
                               uniquingKeysWith: { first, _ in first })
        for window in windows {
            if let frame = saved[window.id] { result[window.id] = frame }
        }
        guard let mainFrame else { return result }
        if entry.windows.count == 1, windows.count == 1, result.isEmpty {
            return [front.id: mainFrame]
        }
        if result[front.id] == nil, !result.values.contains(mainFrame) {
            result[front.id] = mainFrame
        }
        return result
    }
}
