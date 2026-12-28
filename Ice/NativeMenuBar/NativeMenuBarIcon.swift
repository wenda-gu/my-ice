import AppKit

/// Share Ice's built-in choices without depending on the legacy AppState.
enum NativeMenuBarIcon {
    typealias Name = ControlItemImageSet.Name
    private static let key = "MenuBarIcon"

    static func load(from defaults: UserDefaults) -> Name {
        guard let value = defaults.string(forKey: key),
              let name = Name(rawValue: value),
              ControlItemImageSet.userSelectableIceIcons.contains(where: { $0.name == name })
        else { return .iceCube }
        return name
    }

    static func save(_ name: Name, to defaults: UserDefaults) {
        if name == .iceCube {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(name.rawValue, forKey: key)
        }
    }

    static func source(for name: Name, collapsed: Bool) -> ControlItemImage {
        // My Ice originally used a filled cube when collapsed and an outline when expanded.
        guard name != .iceCube,
              let set = ControlItemImageSet.userSelectableIceIcons.first(where: { $0.name == name })
        else { return .catalog(collapsed ? "IceCubeFill" : "IceCubeStroke") }
        return collapsed ? set.hidden : set.visible
    }

    @MainActor
    static func image(for name: Name, collapsed: Bool) -> NSImage? {
        let image: NSImage?
        switch source(for: name, collapsed: collapsed) {
        case .catalog(let asset):
            image = NSImage(named: asset)?.copy() as? NSImage
            image?.size = NSSize(width: 17, height: 17)
        case .symbol(let symbol):
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: name.rawValue)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
        case .builtin, .data:
            return nil
        }
        image?.isTemplate = true
        return image
    }
}
