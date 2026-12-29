import Foundation

/// Membership survives a reveal. Apps switched off outside My Ice are never adopted.
struct NativeLayout {
    static let revealSeconds = 15
    let allowed: [String: Bool]
    let members: Set<String>
    let visible: Set<String>

    var hidden: Set<String> { members.filter { allowed[$0] == false } }

    /// Keep the current reveal reachable, but exclude externally enabled apps.
    func panelIDs(running: Set<String>, revealedID: String?) -> Set<String> {
        var ids = hidden
        if let revealedID, members.contains(revealedID) { ids.insert(revealedID) }
        return ids.intersection(running)
    }

    /// Startup is one-way, including after a force quit or a partial reveal.
    var startupChanges: [String: Bool] {
        changes(for: members, showing: false)
    }

    /// Only replace a reveal we own. Leave manually enabled switches alone.
    func revealChanges(for id: String, replacing previous: String?) -> [String: Bool]? {
        guard hidden.contains(id) || (previous == id && members.contains(id)) else { return nil }
        var result = previous.flatMap { $0 == id ? nil : rehideChanges(for: $0) } ?? [:]
        if hidden.contains(id) { result[id] = true }
        return result
    }

    func rehideChanges(for id: String) -> [String: Bool] {
        guard members.contains(id), allowed[id] == true else { return [:] }
        return [id: false]
    }

    init(allowed: [String: Bool], members: Set<String>, disabledByIce: Set<String>, ownID: String) {
        self.allowed = allowed
        let enabled = Set(allowed.keys.filter { allowed[$0] == true })
        let managed = members.intersection(allowed.keys).subtracting([ownID])
        self.members = managed.intersection(enabled.union(disabledByIce))
        self.visible = enabled.subtracting(self.members).subtracting([ownID])
    }

    func changes(for ids: Set<String>, showing: Bool) -> [String: Bool] {
        let eligible = showing ? hidden : visible.union(members.subtracting(hidden))
        return Dictionary(uniqueKeysWithValues: ids.intersection(eligible).map { ($0, showing) })
    }
}

/// Ordering is a preference, never a source of membership or visibility.
struct LayoutOrder {
    private var hidden: [String]
    private var visible: [String]

    init(defaults: UserDefaults) {
        hidden = defaults.stringArray(forKey: "HiddenAppOrder") ?? []
        visible = defaults.stringArray(forKey: "VisibleAppOrder") ?? []
    }

    func save(to defaults: UserDefaults) {
        defaults.set(hidden, forKey: "HiddenAppOrder")
        defaults.set(visible, forKey: "VisibleAppOrder")
    }

    /// Keep the saved relative order when filtering to running apps.
    /// Newly discovered apps follow in their original alphabetical order.
    func ordered(_ alphabetical: [String], hidden isHidden: Bool) -> [String] {
        var remaining = Set(alphabetical)
        let known = (isHidden ? hidden : visible).filter { remaining.remove($0) != nil }
        return known + alphabetical.filter { remaining.contains($0) }
    }

    func moving(_ id: String, toHidden: Bool, before anchor: String?, in destination: [String]) -> Self? {
        var ids = destination.filter { $0 != id }
        if let anchor {
            guard let index = ids.firstIndex(of: anchor) else { return nil }
            ids.insert(id, at: index)
        } else {
            ids.append(id)
        }
        guard ids != destination else { return nil }
        var result = self
        if toHidden {
            result.hidden = ids
            result.visible.removeAll { $0 == id }
        } else {
            result.visible = ids
            result.hidden.removeAll { $0 == id }
        }
        return result
    }
}

/// Both the insertion line and the final drop use the grid's measured tile frames.
struct LayoutDrop {
    let marker: String
    let after: Bool
    let before: String?

    init?(at point: CGPoint, dragging id: String, ids: [String], frames: [String: CGRect]) {
        let tiles = ids.enumerated().compactMap { index, id in
            frames[id].map { (index: index, frame: $0) }
        }
        guard let first = tiles.first, let last = tiles.last else { return nil }
        let tile: (index: Int, frame: CGRect)
        if point.y < first.frame.minY {
            tile = first
            after = false
        } else if point.y > last.frame.maxY {
            tile = last
            after = true
        } else {
            // Pick the closest row first, including the short final row.
            tile = tiles.min { lhs, rhs in
                let a = lhs.frame, b = rhs.frame
                return (abs(a.midY - point.y), abs(a.midX - point.x))
                     < (abs(b.midY - point.y), abs(b.midX - point.x))
            } ?? first
            // Dropping directly on an icon takes its slot in either direction.
            // The edges always allow precise insertion before or after it.
            if let source = ids.firstIndex(of: id), abs(point.x - tile.frame.midX) <= 16 {
                after = source < tile.index
            } else {
                after = point.x >= tile.frame.midX
            }
        }
        marker = ids[tile.index]
        let index = tile.index + (after ? 1 : 0)
        before = index < ids.count ? ids[index] : nil
    }
}
