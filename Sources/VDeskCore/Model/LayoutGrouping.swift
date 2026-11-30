/// Layouts saved on the current display set first; the rest after. Each group sorted by name.
public struct LayoutGroups: Sendable {
    public var matching: [Layout]
    public var other: [Layout]
}

public enum LayoutGrouping {
    public static func group(_ layouts: [Layout], current: DisplaySet) -> LayoutGroups {
        let byName = layouts.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let isMatch: (Layout) -> Bool = { !current.displays.isEmpty && $0.displaySet.sameDisplays(as: current) }
        return LayoutGroups(matching: byName.filter(isMatch), other: byName.filter { !isMatch($0) })
    }
}
