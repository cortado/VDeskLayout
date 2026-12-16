/// Orders window moves so two in a row never go to the same desktop when it can be avoided.
/// The Dock route ends each move on the target desktop, and a move *to* the desktop on screen
/// first has to switch away (two switches instead of one). Order within one target is kept.
public enum MoveOrder {
    public static func interleave<T>(_ items: [T], key: (T) -> UInt64) -> [T] {
        var groups: [(key: UInt64, items: [T])] = []
        for item in items {
            let k = key(item)
            if let i = groups.firstIndex(where: { $0.key == k }) { groups[i].items.append(item) }
            else { groups.append((k, [item])) }
        }
        var result: [T] = []
        var last: UInt64?
        while let pick = groups.indices.filter({ groups[$0].key != last }).max(by: { groups[$0].items.count < groups[$1].items.count || (groups[$0].items.count == groups[$1].items.count && $0 > $1) })
                ?? groups.indices.first {
            result.append(groups[pick].items.removeFirst())
            last = groups[pick].key
            if groups[pick].items.isEmpty { groups.remove(at: pick) }
        }
        return result
    }
}
