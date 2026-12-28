import AppKit

/// AppKit owns tracking, click-away dismissal, scrolling, and submenu placement.
@MainActor
final class NativePanel: NSObject, NSMenuDelegate {
    private let manager: NativeMenuBarManager
    private let showSettings: () -> Void

    init(manager: NativeMenuBarManager, showSettings: @escaping () -> Void) {
        self.manager = manager
        self.showSettings = showSettings
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let ids = manager.layout?.panelIDs(running: running, revealedID: manager.revealedID) ?? []
        let apps = ids.map(LayoutApp.init).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for app in apps {
            let item = NSMenuItem(title: app.name, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: app.name)
            submenu.identifier = NSUserInterfaceItemIdentifier(app.id)
            submenu.autoenablesItems = false
            submenu.delegate = self
            item.submenu = submenu
            item.view = AppRow(app: app) { [weak self] in self?.select(app.id, .press) }
            menu.addItem(item)
        }
        if apps.isEmpty {
            menu.addItem(withTitle: "No running hidden apps", action: nil, keyEquivalent: "").isEnabled = false
        }
        menu.addItem(.separator())
        let settings = CommandItem("Menu Bar Layout…", perform: showSettings)
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settings)
        return menu
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        // A submenu keeps the corresponding parent highlighted while the
        // pointer moves into it. Keyboard navigation follows the same path.
        guard menu.supermenu == nil else { return }
        for candidate in menu.items {
            (candidate.view as? AppRow)?.isHighlighted = candidate === item
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let id = menu.identifier?.rawValue else { return }
        menu.removeAllItems()
        if let connection = manager.menus.connection(for: id) {
            if connection.populate(menu) { return }
            let filled = connection.populateSnapshot(menu) { [weak self, weak connection] selection in
                guard let self, let connection, !connection.app.isTerminated,
                      self.manager.menus.connection(for: id) === connection else { return }
                self.manager.revealTemporarily(id, action: .showMenu, selection: selection)
                if self.manager.message != nil { self.showSettings() }
            }
            if filled { return }
            menu.addItem(CommandItem("Open Menu…") { [weak self] in self?.select(id, .showMenu) })
        } else if #available(macOS 27.3, *) {
            menu.addItem(CommandItem("Allow Control of \(menu.title)…") {
                _ = NativeAppMenu.hasAccess(to: id, prompt: true)
            })
        } else {
            menu.addItem(withTitle: "Requires macOS 27.3", action: nil, keyEquivalent: "").isEnabled = false
        }
    }

    private func select(_ id: String, _ action: NativeAppMenu.Action) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { return }
        manager.revealTemporarily(id, action: action)
        if manager.message != nil { showSettings() }
    }
}

/// A normal submenu parent consumes clicks to expand the submenu. Give its
/// content a primary action while leaving hover tracking to the menu.
@MainActor
final class AppRow: NSView {
    private let activate: () -> Void
    private let selection = NSVisualEffectView()
    private let image = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let chevron = NSImageView()

    var isHighlighted: Bool {
        get { !selection.isHidden }
        set {
            selection.isHidden = !newValue
            let color: NSColor = newValue ? .selectedMenuItemTextColor : .labelColor
            name.textColor = color
            chevron.contentTintColor = color
            if image.image?.isTemplate == true { image.contentTintColor = color }
        }
    }

    init(app: LayoutApp, activate: @escaping () -> Void) {
        self.activate = activate
        super.init(frame: NSRect(x: 0, y: 0, width: 242, height: 32))
        autoresizingMask = [.width]
        selection.frame = bounds.insetBy(dx: 4, dy: 1)
        selection.autoresizingMask = [.width, .height]
        selection.material = .selection
        selection.blendingMode = .withinWindow
        selection.state = .active
        selection.isEmphasized = true
        selection.wantsLayer = true
        selection.layer?.cornerRadius = 7
        selection.layer?.masksToBounds = true
        addSubview(selection)
        image.image = NativeStatusArtwork.image(for: app.id)
            ?? NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: nil)
        image.imageScaling = .scaleProportionallyUpOrDown
        let side = min(22, image.image?.size.width ?? 18)
        image.frame = NSRect(x: 23 - side / 2, y: 16 - side / 2, width: side, height: side)
        addSubview(image)
        name.stringValue = app.name
        name.lineBreakMode = .byTruncatingTail
        name.frame = NSRect(x: 40, y: 7, width: 173, height: 18)
        name.autoresizingMask = [.width]
        addSubview(name)
        chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        chevron.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
        chevron.frame = NSRect(x: 217, y: 9, width: 12, height: 14)
        chevron.autoresizingMask = [.minXMargin]
        addSubview(chevron)
        isHighlighted = false
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .inVisibleRect, .activeAlways],
                                       owner: self, userInfo: nil))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(app.name)
    }

    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) {
        isHighlighted = true
    }

    override func mouseExited(with event: NSEvent) {
        isHighlighted = enclosingMenuItem?.isHighlighted == true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            _ = accessibilityPerformPress()
        }
    }

    override func accessibilityPerformPress() -> Bool {
        enclosingMenuItem?.menu?.cancelTrackingWithoutAnimation()
        DispatchQueue.main.async { [activate] in activate() }
        return true
    }
}

@MainActor
final class CommandItem: NSMenuItem {
    private let perform: () -> Void

    init(_ title: String, perform: @escaping () -> Void) {
        self.perform = perform
        super.init(title: title, action: #selector(runCommand), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("Menu items are created in code") }
    @objc private func runCommand() { perform() }
}
