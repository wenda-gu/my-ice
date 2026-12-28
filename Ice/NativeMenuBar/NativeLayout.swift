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
