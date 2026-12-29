import SwiftUI

/// On macOS 27, MenuBarAgent draws one window. Don't initialize the legacy
/// dividers, event taps, screen capture, or updater on this path.
@MainActor
final class NativeIceDelegate: NSObject, NSApplicationDelegate {
    private let manager = NativeMenuBarManager()
    private let access = MenuBarAccess()
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var showingPanel = false
    private lazy var panel = NativePanel(manager: manager) { [weak self] in self?.showSettings() }
    private lazy var window: NSWindow = {
        let layout = NativeLayoutView(manager: manager) { [weak self] in self?.requestAccess() }
        let window = NSWindow(contentViewController: NSHostingController(rootView: layout))
        window.title = "My Ice"
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.setContentSize(NSSize(width: 770, height: 650))
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }()

    static func run() {
        let app = NSApplication.shared
        let delegate = NativeIceDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        status.autosaveName = "SItem"
        status.button?.target = self
        status.button?.action = #selector(clicked)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        manager.didUpdate = { [weak self] in
            guard let self else { return }
            updateIcon()
            if manager.layout == nil { window.orderOut(nil) }
        }
        manager.onRehideFailure = { [weak self] in self?.showSettings() }
        manager.menus.onSystemAccessGranted = { [weak self] in
            guard let self, !showingPanel else { return }
            manager.refresh()
            manager.prepareMenus()
        }
        let event = NSAppleEventManager.shared().currentAppleEvent
        let loginLaunch = event?.eventID == kAEOpenApplication &&
            event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(runningAppsChanged(_:)), name: name, object: nil)
        }
        manager.start()
        manager.prepareMenus()
        updateIcon()
        if !loginLaunch || (manager.layout != nil && manager.message != nil) {
            showSettings()
        }
    }

    @objc private func runningAppsChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let id = app.bundleIdentifier, let members = manager.layout?.members, members.contains(id) else { return }
        manager.menus.sync(members: members)
    }

    private func updateIcon() {
        let collapsed = !showingPanel
        let image = NativeMenuBarIcon.image(for: manager.iconName, collapsed: collapsed)
        status.button?.image = image ?? NSImage(systemSymbolName: collapsed ? "circle.fill" : "circle", accessibilityDescription: "My Ice")
        status.button?.setAccessibilityLabel("My Ice")
    }

    @objc private func clicked() {
        manager.stopPreparingMenus()
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            menu.addItem(withTitle: "Menu Bar Layout…", action: #selector(showSettings), keyEquivalent: ",").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit My Ice", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            status.menu = menu
            status.button?.performClick(nil)
            status.menu = nil
        } else {
            manager.refresh()
            guard manager.layout?.members.isEmpty == false, manager.message == nil,
                  let button = status.button else { return showSettings() }
            showingPanel = true
            updateIcon()
            status.menu = panel.makeMenu()
            button.performClick(nil)
            status.menu = nil
            showingPanel = false
            updateIcon()
        }
    }

    @objc private func showSettings() {
        NSApp.activate()
        guard manager.layout != nil else { return requestAccess() }
        window.makeKeyAndOrderFront(nil)
    }

    private func requestAccess() {
        access.present { [weak self] url in
            guard let self else { return }
            do {
                let firstConnection = manager.layout == nil
                try manager.connect(url)
                if firstConnection { manager.prepareMenus() }
                showSettings()
            } catch {
                let alert = NSAlert()
                alert.messageText = "Couldn’t connect to Menu Bar Controls"
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "Try Again")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() == .alertFirstButtonReturn { requestAccess() }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if manager.revealAll(forget: false) { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Some apps may still be hidden."
        alert.informativeText = "Reconnect to Menu Bar Controls or restore the switches in System Settings → Menu Bar → Menu Bar Controls."
        alert.addButton(withTitle: "Return to Layout")
        alert.addButton(withTitle: "Quit Anyway")
        if alert.runModal() == .alertSecondButtonReturn { return .terminateNow }
        showSettings()
        return .terminateCancel
    }
}
