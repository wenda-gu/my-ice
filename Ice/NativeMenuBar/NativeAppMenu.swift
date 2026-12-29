import AppKit
import ApplicationServices

enum NativeAppMenu {
    static func hasAccess(to id: String) -> Bool {
        guard !id.isEmpty else { return false }
        guard #available(macOS 27.3, *) else { return AXIsProcessTrusted() }
        return checkAccess(to: [id], prompt: false)
    }

    // Never translate a named app request into a system-wide prompt.
    @available(macOS 27.3, *)
    static func checkAccess(to ids: Set<String>, prompt: Bool) -> Bool {
        guard !ids.isEmpty, !ids.contains(""),
              !ids.contains(kAXTrustedCheckTargetAllApplications as String) else { return false }
        let options: [String: Any] = [
            kAXTrustedCheckOptionTargetBundleIdentifier as String: ids.sorted(),
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt
        ]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    enum Action {
        case press, showMenu

        var accessibilityAction: String {
            switch self {
            case .press: kAXPressAction
            case .showMenu: kAXShowMenuAction
            }
        }
    }

    /// Never substitute a primary click for a context menu or vice versa.
    @MainActor
    static func perform(_ action: Action, for id: String, app: NSRunningApplication) async -> Bool {
        let target = AXUIElementCreateApplication(app.processIdentifier)
        for delay in [180, 320, 500, 650] {
            do {
                try await Task.sleep(for: .milliseconds(delay))
            } catch { return false }
            guard !Task.isCancelled, !app.isTerminated, hasAccess(to: id) else { return false }
            guard let item = statusItem(of: target) else { continue }
            return AXUIElementPerformAction(item, action.accessibilityAction as CFString) == .success
        }
        return false
    }

    static func publishedMenu(of item: AXUIElement) -> AXUIElement? {
        children(item).first { attribute($0, kAXRoleAttribute) as? String == kAXMenuRole }
    }

    @MainActor
    static func addCommands(from source: AXUIElement, to menu: NSMenu, depth: Int) {
        guard depth < 5 else { return }
        for child in children(source) {
            guard attribute(child, kAXRoleAttribute) as? String == kAXMenuItemRole else { continue }
            guard let title = attribute(child, kAXTitleAttribute) as? String, !title.isEmpty else {
                if menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) }
                continue
            }
            let item = CommandItem(title) {
                // A retained menu can change while the submenu is open.
                guard attribute(child, kAXTitleAttribute) as? String == title,
                      AXUIElementPerformAction(child, kAXPressAction as CFString) == .success else {
                    NSSound.beep()
                    return
                }
            }
            item.isEnabled = attribute(child, kAXEnabledAttribute) as? Bool ?? true
            if let mark = attribute(child, kAXMenuItemMarkCharAttribute) as? String, !mark.isEmpty {
                item.state = .on
            }
            if let nested = children(child).first(where: { attribute($0, kAXRoleAttribute) as? String == kAXMenuRole }) {
                let submenu = NSMenu(title: title)
                submenu.autoenablesItems = false
                addCommands(from: nested, to: submenu, depth: depth + 1)
                item.submenu = submenu
            }
            menu.addItem(item)
        }
    }

    static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementSetMessagingTimeout(element, 0.15)
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    static func element(_ parent: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = attribute(parent, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func statusItem(of target: AXUIElement) -> AXUIElement? {
        guard let bar = element(target, kAXExtrasMenuBarAttribute) else { return nil }
        let items = children(bar)
        guard items.count == 1, let item = items.first else { return nil }
        AXUIElementSetMessagingTimeout(item, 0.35)
        return item
    }
}
