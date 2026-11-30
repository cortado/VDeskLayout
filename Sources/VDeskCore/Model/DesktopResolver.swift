/// Finds the live desktop a stored `DesktopRef` points to.
public enum DesktopResolver {
    /// Same display and position first; otherwise the same global "Desktop N"; otherwise nil.
    public static func resolve(_ ref: DesktopRef, in desktops: [SpaceInfo]) -> SpaceInfo? {
        if let exact = desktops.first(where: {
            $0.displayUUID.caseInsensitiveCompare(ref.displayUUID) == .orderedSame
                && $0.indexOnDisplay == ref.indexOnDisplay
        }) {
            return exact
        }
        return desktops.first { $0.globalNumber == ref.globalNumber }
    }
}
