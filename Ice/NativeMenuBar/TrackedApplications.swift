import Foundation

/// Menu Bar Controls stores alternating location/record pairs in one binary preference.
/// Keep opaque locations and future fields intact. Never synthesize a missing app.
struct TrackedApplications {
    enum Failure: LocalizedError {
        case unreadable, format, conflict, writeFailed

        var errorDescription: String? {
            switch self {
            case .unreadable: "My Ice couldn’t read Menu Bar Controls. Allow access again to reconnect."
            case .format: "This version of Menu Bar Controls has an unfamiliar format. No changes were made."
            case .conflict: "Menu Bar Controls changed. Refresh the list and try again."
            case .writeFailed: "Couldn't verify the change. Check System Settings → Menu Bar → Menu Bar Controls."
            }
        }
    }

    private let pairs: [Any]
    private let indices: [String: Int]
    let allowed: [String: Bool]

    init(data: Data) throws {
        guard let pairs = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any],
              pairs.count.isMultiple(of: 2) else { throw Failure.format }

        var indices = [String: Int]()
        var states = [String: Bool]()
        for index in stride(from: 0, to: pairs.count, by: 2) {
            guard let key = pairs[index] as? [String: Any],
                  let record = pairs[index + 1] as? [String: Any] else { throw Failure.format }
            guard let bundle = key["bundle"] as? [String: Any],
                  let id = bundle["_0"] as? String, !id.isEmpty else { continue }
            guard indices[id] == nil,
                  let location = record["location"] as? NSDictionary, location.isEqual(to: key),
                  let flag = record["isAllowed"] as? NSNumber,
                  CFGetTypeID(flag) == CFBooleanGetTypeID() else { throw Failure.format }
            indices[id] = index + 1
            states[id] = flag.boolValue
        }
        self.pairs = pairs
        self.indices = indices
        self.allowed = states
    }

    func encoding(_ changes: [String: Bool]) throws -> Data {
        var updated = pairs
        for (id, enabled) in changes {
            guard let index = indices[id], var record = updated[index] as? [String: Any] else {
                throw Failure.conflict
            }
            record["isAllowed"] = enabled
            updated[index] = record
        }
        return try PropertyListSerialization.data(fromPropertyList: updated, format: .binary, options: 0)
    }
}

/// Address the file selected by the user through cfprefsd, so MenuBarAgent sees the change.
/// Only update trackedApplications, never replace the entire Control Center domain.
struct MenuBarPreferences {
    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist")

    let url: URL
    private var domain: CFString { url.deletingPathExtension().path as CFString }
    private var key: CFString { "trackedApplications" as CFString }

    private func read() throws -> Data {
        guard FileManager.default.isReadableFile(atPath: url.path),
              CFPreferencesAppSynchronize(domain),
              let data = CFPreferencesCopyAppValue(key, domain) as? Data else {
            throw TrackedApplications.Failure.unreadable
        }
        return data
    }

    func states() throws -> [String: Bool] {
        try TrackedApplications(data: read()).allowed
    }

    func apply(_ changes: [String: Bool], expecting previous: [String: Bool]) throws {
        guard !changes.isEmpty else { return }
        let data = try read()
        let current = try TrackedApplications(data: data)
        guard changes.keys.allSatisfy({ current.allowed[$0] == previous[$0] }) else {
            throw TrackedApplications.Failure.conflict
        }
        let updated = try current.encoding(changes)
        guard try read() == data else { throw TrackedApplications.Failure.conflict }
        CFPreferencesSetAppValue(key, updated as CFData, domain)
        guard CFPreferencesAppSynchronize(domain) else { throw TrackedApplications.Failure.writeFailed }
        let result = try states()
        guard changes.allSatisfy({ result[$0.key] == $0.value }) else {
            throw TrackedApplications.Failure.writeFailed
        }
    }
}
