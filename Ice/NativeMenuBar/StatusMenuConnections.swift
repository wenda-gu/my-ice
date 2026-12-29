import AppKit
import ApplicationServices

/// Menu references belong to a running process. Only permission request
/// history survives a restart.
@MainActor
final class StatusMenuConnections {
    private let requestedKey = "MenuControlRequests"
    private static let systemRequestKey = "SystemMenuControlRequested"
    private var connections: [String: StatusMenuConnection] = [:]
    private var requestTask: Task<Void, Never>?
    var onSystemAccessGranted: (() -> Void)?

    static func pendingRequests(running: Set<String>, members: Set<String>,
                                considered: Set<String>, allowed: Set<String>) -> Set<String> {
        members.intersection(running).subtracting(considered).subtracting(allowed)
    }

    func sync(members: Set<String>) {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let targets = members.intersection(running)
        for id in Array(connections.keys) where !targets.contains(id) {
            remove(id)
        }
        for id in targets {
            let previous = connections[id]
            if let current = connection(for: id), current !== previous { current.discover() }
        }

        guard #available(macOS 27.3, *) else {
            if targets.isEmpty { requestTask?.cancel() }
            if Self.needsInitialSystemRequest(targets: targets, trusted: AXIsProcessTrusted(), defaults: .standard) {
                requestSystemAccess()
            }
            return
        }

        // Coalesce named app requests at login.
        requestTask?.cancel()
        guard !targets.isEmpty else { return }
        requestTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
            self?.requestAccess(members: members)
        }
    }

    // Older systems have one grant for every app. Remember an existing grant
    // too, so revoking it later won't immediately trigger another prompt.
    static func needsInitialSystemRequest(targets: Set<String>, trusted: @autoclosure () -> Bool,
                                          defaults: UserDefaults) -> Bool {
        guard !targets.isEmpty, !defaults.bool(forKey: systemRequestKey) else { return false }
        defaults.set(true, forKey: systemRequestKey)
        return !trusted()
    }

    func requestMenuControl() {
        if #available(macOS 27.3, *) {
            MenuBarClick.requestAccess()
        } else {
            UserDefaults.standard.set(true, forKey: Self.systemRequestKey)
            requestSystemAccess()
        }
    }

    private func requestSystemAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)

        // The system prompt is asynchronous. Resume startup once after approval,
        // without polling indefinitely if the user dismisses it.
        requestTask?.cancel()
        requestTask = Task { [weak self] in
            for _ in 0..<120 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                // Wait for any open menu or layout drag to finish.
                if RunLoop.main.currentMode == .eventTracking { continue }
                if MenuBarClick.permitted {
                    self.onSystemAccessGranted?()
                    return
                }
            }
        }
    }

    @available(macOS 27.3, *)
    private func requestAccess(members: Set<String>) {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let targets = members.intersection(running)
        let defaults = UserDefaults.standard
        let considered = Set(defaults.stringArray(forKey: requestedKey) ?? [])
        guard !targets.isSubset(of: considered) else { return }
        let allowed = targets.filter { NativeAppMenu.hasAccess(to: $0) }
        let pending = Self.pendingRequests(running: running, members: members,
                                           considered: considered, allowed: allowed)
        // A denial or later revocation must not trigger automatic retries.
        defaults.set(considered.union(targets).sorted(), forKey: requestedKey)
        if !pending.isEmpty { _ = NativeAppMenu.checkAccess(to: pending, prompt: true) }
    }

    private func remove(_ id: String) {
        connections.removeValue(forKey: id)?.stopListening()
    }

    func connection(for id: String) -> StatusMenuConnection? {
        guard NativeAppMenu.hasAccess(to: id) else {
            remove(id)
            return nil
        }
        if let current = connections[id], !current.app.isTerminated { return current }
        remove(id)
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { return nil }
        let connection = StatusMenuConnection(app: app)
        connections[id] = connection
        return connection
    }

    /// Called while the original items are still present, before collapsing.
    func discover(_ ids: Set<String>) {
        for id in ids { connection(for: id)?.discover() }
    }

    func stopListening(for id: String) {
        connections[id]?.stopListening()
    }
}

/// Capture menus published directly or attached only during tracking. Observe
/// open/close events only while one managed status item is temporarily visible.
@MainActor
final class StatusMenuConnection {
    let app: NSRunningApplication
    private let target: AXUIElement
    private var observer: AXObserver?
    private var source: AXUIElement?
    private var trackingMenu: AXUIElement?
    private var snapshot: StatusMenuSnapshot?
    private var didClose: (() -> Void)?
    private var dismissOnOpen = false

    func armDismissal() {
        dismissOnOpen = true
    }

    init(app: NSRunningApplication) {
        self.app = app
        target = AXUIElementCreateApplication(app.processIdentifier)
    }

    func discover() {
        guard !app.isTerminated, let item = NativeAppMenu.statusItem(of: target),
              let menu = NativeAppMenu.publishedMenu(of: item) else { return }
        source = menu
    }

    /// Check only the top level during automatic discovery. Build command
    /// submenus lazily when the user actually hovers over this row.
    func hasCommands() -> Bool {
        guard !app.isTerminated else { return false }
        discover()
        guard let source else { return false }
        return NativeAppMenu.children(source).contains { child in
            NativeAppMenu.attribute(child, kAXRoleAttribute) as? String == kAXMenuItemRole &&
                (NativeAppMenu.attribute(child, kAXTitleAttribute) as? String)?.isEmpty == false
        }
    }

    func populate(_ menu: NSMenu) -> Bool {
        guard !app.isTerminated else { return false }
        discover()
        guard let source else { return false }
        NativeAppMenu.addCommands(from: source, to: menu, depth: 0)
        if menu.items.isEmpty { self.source = nil }
        return !menu.items.isEmpty
    }

    var availableAfterHiding: Bool {
        hasCommands() || (snapshot != nil && MenuBarClick.permitted)
    }

    func populateSnapshot(_ menu: NSMenu, select: @escaping (StatusMenuSnapshot.Selection) -> Void) -> Bool {
        guard !app.isTerminated, let snapshot, MenuBarClick.permitted else { return false }
        snapshot.populate(menu, select: select)
        return true
    }

    /// Only act on a new status menu observed during this reveal. On a
    /// mismatch the refreshed native menu stays open for manual selection.
    func invoke(_ selection: StatusMenuSnapshot.Selection) async {
        for _ in 0..<12 {
            guard !Task.isCancelled, observer != nil, !app.isTerminated, MenuBarClick.permitted else { return }
            if let menu = trackingMenu {
                let items = NativeAppMenu.children(menu)
                guard let current = StatusMenuSnapshot.read(items),
                      selection.matches(current), NSEvent.pressedMouseButtons == 0 else { return }
                let item = items[selection.index]
                var pid: pid_t = 0
                guard AXUIElementGetPid(item, &pid) == .success, pid == app.processIdentifier,
                      NativeAppMenu.attribute(item, kAXEnabledAttribute) as? Bool == true else { return }
                AXUIElementPerformAction(item, kAXPressAction as CFString)
                return
            }
            do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
        }
    }

    @discardableResult
    func listen(didClose: @escaping () -> Void) -> Bool {
        stopListening()
        var candidate: AXObserver?
        let result = AXObserverCreate(app.processIdentifier, { observer, element, event, context in
            guard let context else { return }
            MainActor.assumeIsolated {
                let connection = Unmanaged<StatusMenuConnection>.fromOpaque(context).takeUnretainedValue()
                connection.receive(observer, element, event as String)
            }
        }, &candidate)
        guard result == .success, let candidate else { return false }
        for event in [kAXMenuOpenedNotification, kAXMenuClosedNotification] {
            guard AXObserverAddNotification(candidate, target, event as CFString,
                                             Unmanaged.passUnretained(self).toOpaque()) == .success else { return false }
        }
        observer = candidate
        self.didClose = didClose
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(candidate), .commonModes)
        return true
    }

    func stopListening() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        dismissOnOpen = false
        observer = nil
        trackingMenu = nil
        didClose = nil
    }

    private func receive(_ sender: AXObserver, _ element: AXUIElement, _ event: String) {
        guard let observer, CFEqual(sender, observer), !app.isTerminated,
              let id = app.bundleIdentifier, NativeAppMenu.hasAccess(to: id) else { return }
        if event == kAXMenuOpenedNotification, isStatusMenu(element) {
            source = element
            trackingMenu = element
            snapshot = StatusMenuSnapshot.read(NativeAppMenu.children(element))
            if dismissOnOpen {
                dismissOnOpen = false
                // Cancel only this app's verified status menu. Never send global Escape.
                AXUIElementPerformAction(element, kAXCancelAction as CFString)
            }
        } else if event == kAXMenuClosedNotification, let trackingMenu, CFEqual(trackingMenu, element) {
            let finish = didClose
            stopListening()
            finish?()
        }
    }

    private func isStatusMenu(_ menu: AXUIElement) -> Bool {
        var pid: pid_t = 0
        guard AXUIElementGetPid(menu, &pid) == .success, pid == app.processIdentifier,
              NativeAppMenu.attribute(menu, kAXRoleAttribute) as? String == kAXMenuRole else { return false }

        // An app may also open File, Edit or a document context menu.
        // Only accept a menu linked to its status item or extras bar.
        if let bar = NativeAppMenu.element(target, kAXExtrasMenuBarAttribute) {
            let parent = NativeAppMenu.element(menu, kAXParentAttribute)
            if let parent, CFEqual(parent, bar) { return true }
            for item in NativeAppMenu.children(bar) {
                if let parent, CFEqual(parent, item) { return true }
                if let child = NativeAppMenu.publishedMenu(of: item), CFEqual(child, menu) { return true }
            }
        }
        // MenuBarAgent may host the button, leaving AXExtrasMenuBar empty.
        // A tracked menu can still have its own non-main menu bar as parent.
        if let parent = NativeAppMenu.element(menu, kAXParentAttribute),
           NativeAppMenu.attribute(parent, kAXRoleAttribute) as? String == kAXMenuBarRole,
           let main = NativeAppMenu.element(target, kAXMenuBarAttribute), !CFEqual(main, parent) {
            return true
        }
        // Cat Cursor can detach the menu before the notification is delivered.
        guard app.bundleIdentifier == "com.catcursor.mac" else { return false }
        let titles = NativeAppMenu.children(menu).compactMap {
            NativeAppMenu.attribute($0, kAXTitleAttribute) as? String
        }
        return Self.matchesCatCursorCommands(titles)
    }

    static func matchesCatCursorCommands(_ titles: [String]) -> Bool {
        titles.first == "Open Cat Cursor" && titles.last == "Quit" && titles.count >= 3
    }
}
