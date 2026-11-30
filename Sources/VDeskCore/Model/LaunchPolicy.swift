/// What to do with apps in a layout that are not running (a user setting).
public enum LaunchPolicy: String, CaseIterable, Sendable {
    case ask, always, never

    /// The bundle IDs to launch without asking, or nil when the confirmation dialog must be shown.
    public func preselected(_ plan: ApplyPlan) -> Set<String>? {
        let all = Set(plan.toLaunch.map(\.entry.bundleID))
        switch self {
        case .ask: return all.isEmpty ? [] : nil
        case .always: return all
        case .never: return []
        }
    }
}
