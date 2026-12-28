import AppKit
import ApplicationServices

/// Some apps destroy the AX elements on every close. Keep just the display
/// values for their flat menus, scoped to the running app's connection.
struct StatusMenuSnapshot: Equatable {
    enum Row: Equatable {
        case separator
        case command(String, enabled: Bool, checked: Bool)
    }

    let rows: [Row]

    struct Selection {
        let snapshot: StatusMenuSnapshot
        let index: Int

        /// Never dispatch by position alone, or guess between duplicate titles.
        func matches(_ current: StatusMenuSnapshot) -> Bool {
            guard snapshot == current, current.rows.indices.contains(index),
                  case let .command(title, true, _) = current.rows[index], !title.isEmpty else { return false }
            return !current.rows.enumerated().contains { offset, row in
                guard offset != index, case let .command(other, _, _) = row else { return false }
                return other == title
            }
        }
    }

    static func read(_ items: [AXUIElement]) -> Self? {
        var rows: [Row] = []
        for item in items {
            guard NativeAppMenu.attribute(item, kAXRoleAttribute) as? String == kAXMenuItemRole,
                  let title = NativeAppMenu.attribute(item, kAXTitleAttribute) as? String,
                  let enabled = NativeAppMenu.attribute(item, kAXEnabledAttribute) as? Bool,
                  NativeAppMenu.children(item).isEmpty else { return nil }
            if title.isEmpty {
                guard !enabled else { return nil }
                rows.append(.separator)
            } else {
                let mark = NativeAppMenu.attribute(item, kAXMenuItemMarkCharAttribute) as? String
                rows.append(.command(title, enabled: enabled, checked: mark?.isEmpty == false))
            }
        }
        guard rows.contains(where: { $0 != .separator }) else { return nil }
        return Self(rows: rows)
    }

    @MainActor
    func populate(_ menu: NSMenu, select: @escaping (Selection) -> Void) {
        for (index, row) in rows.enumerated() {
            switch row {
            case .separator:
                menu.addItem(.separator())
            case let .command(title, enabled, checked):
                let selection = Selection(snapshot: self, index: index)
                let item = CommandItem(title) { select(selection) }
                item.isEnabled = enabled
                item.state = checked ? .on : .off
                menu.addItem(item)
            }
        }
    }
}
