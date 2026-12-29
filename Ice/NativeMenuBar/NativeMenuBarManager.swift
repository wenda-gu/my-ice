import SwiftUI
import OSLog

@MainActor
final class NativeMenuBarManager: ObservableObject {
    private let defaults = UserDefaults.standard
    private let bookmarkKey = "MenuBarControlsBookmark"
    private let membersKey = "HiddenApplications"
    private let disabledKey = "DisabledByMyIce"
    private var store: MenuBarPreferences?
    private var scopedURL: URL?

    @Published var iconName = NativeMenuBarIcon.load(from: .standard) {
        didSet {
            NativeMenuBarIcon.save(iconName, to: defaults)
            didUpdate?()
        }
    }

    @Published private var order = LayoutOrder(defaults: .standard) {
        didSet { order.save(to: defaults) }
    }
    @Published private(set) var layout: NativeLayout?
    @Published private(set) var revealedID: String?
    let menus = StatusMenuConnections()
    private var menuHelp: MenuHelpPanel?
    private var rehideTask: Task<Void, Never>?
    @Published var message: String?
    var didUpdate: (() -> Void)?
    var onRehideFailure: (() -> Void)?

    private var startupTask: Task<Void, Never>?
    private var preparingID: String?
    private static let log = Logger(subsystem: "com.wendagu.MyIce", category: "StartupMenus")

    func prepareMenus() {
        guard MenuBarClick.permitted, let layout, startupTask == nil else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let targets = layout.hidden.intersection(running).sorted()
        guard !targets.isEmpty else { return }
        startupTask = Task { [weak self] in
            defer { if !Task.isCancelled { self?.startupTask = nil } }
            var connected = 0
            for id in targets {
                do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
                for _ in 0..<12 {
                    if MenuBarClick.idle() { break }
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                }
                guard MenuBarClick.idle(), !Task.isCancelled, self?.revealedID == nil else { return }
                await self?.prepareMenu(id)
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                if self?.layout?.hidden.contains(id) == true,
                   self?.menus.connection(for: id)?.availableAfterHiding == true { connected += 1 }
            }
            Self.log.notice("Startup menus available after hiding: \(connected) of \(targets.count)")
        }
    }

    func stopPreparingMenus() {
        startupTask?.cancel()
        startupTask = nil
        if let preparingID { endReveal(preparingID) }
    }

    private func prepareMenu(_ id: String) async {
        guard MenuBarClick.permitted, message == nil,
              let layout, layout.hidden.contains(id),
              let connection = menus.connection(for: id), !connection.hasCommands(),
              MenuBarClick.locate(connection.app) == nil,
              let changes = layout.revealChanges(for: id, replacing: nil),
              apply(changes, members: savedMembers) else { return }
        preparingID = id
        revealedID = id
        defer {
            if !Task.isCancelled, preparingID == id { endReveal(id) }
        }
        guard connection.listen(didClose: { [weak self] in self?.endReveal(id) }) else { return }
        for _ in 0..<8 {
            do { try await Task.sleep(for: .milliseconds(140)) } catch { return }
            guard preparingID == id, !connection.app.isTerminated, !Task.isCancelled,
                  !connection.hasCommands() else { return }
            guard let button = MenuBarClick.locate(connection.app) else { continue }
            do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
            guard !Task.isCancelled, preparingID == id else { return }
            guard !connection.hasCommands() else { return }
            guard await button.rightClick(beforePress: connection.armDismissal) else { return }
            // Stop after one click. The close callback normally re-hides immediately.
            for _ in 0..<20 {
                guard preparingID == id else { return }
                do { try await Task.sleep(for: .milliseconds(75)) } catch { return }
            }
            return
        }
    }

    private var savedMembers: Set<String> {
        get { Set(defaults.stringArray(forKey: membersKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: membersKey) }
    }

    private var disabledByIce: Set<String> {
        get { Set(defaults.stringArray(forKey: disabledKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: disabledKey) }
    }

    func start() {
        guard let bookmark = defaults.data(forKey: bookmarkKey) else { return }
        do {
            var stale = false
            let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                              relativeTo: nil, bookmarkDataIsStale: &stale)
            try connect(url, remember: stale)
            // Only apply on launch. Refreshing after a manual reveal must leave it open.
            guard let changes = layout?.startupChanges, !changes.isEmpty else { return }
            apply(changes, members: savedMembers)
        } catch {
            message = error.localizedDescription
        }
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "Menu Bar Controls"
        panel.message = "Select group.com.apple.controlcenter.plist to read and change per-app menu bar switches."
        panel.prompt = "Allow Access"
        panel.directoryURL = MenuBarPreferences.file.deletingLastPathComponent()
        panel.allowedContentTypes = [.propertyList]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try connect(url, remember: true)
        } catch {
            message = error.localizedDescription
        }
    }

    private func connect(_ url: URL, remember: Bool) throws {
        guard url.standardizedFileURL == MenuBarPreferences.file.standardizedFileURL else {
            message = "Choose group.com.apple.controlcenter.plist in Control Center’s Preferences folder."
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        do {
            let preferences = MenuBarPreferences(url: url)
            let states = try preferences.states()
            if remember {
                defaults.set(try url.bookmarkData(options: .minimalBookmark), forKey: bookmarkKey)
            }
            scopedURL?.stopAccessingSecurityScopedResource()
            scopedURL = scoped ? url : nil
            store = preferences
            update(states)
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    private func update(_ states: [String: Bool]) {
        let current = NativeLayout(
            allowed: states,
            members: savedMembers,
            disabledByIce: disabledByIce,
            ownID: Bundle.main.bundleIdentifier ?? ""
        )
        if disabledByIce != current.hidden { disabledByIce = current.hidden }
        if let revealedID, current.rehideChanges(for: revealedID).isEmpty {
            cancelReveal()
        }
        menus.sync(members: current.members)
        layout = current
        message = nil
        didUpdate?()
    }

    func refresh() {
        guard let store else { return }
        do {
            update(try store.states())
        } catch {
            message = error.localizedDescription
        }
    }

    func apps(_ ids: Set<String>, hidden: Bool) -> [LayoutApp] {
        let byID = Dictionary(uniqueKeysWithValues: ids.map { ($0, LayoutApp(id: $0)) })
        let alphabetical = byID.values.sorted {
            let comparison = $0.name.localizedStandardCompare($1.name)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
        return order.ordered(alphabetical.map(\.id), hidden: hidden).compactMap { byID[$0] }
    }

    func move(_ id: String, toHidden: Bool, before anchor: String? = nil) {
        guard let layout, layout.members.contains(id) || layout.visible.contains(id) else { return }
        let destination = toHidden ? layout.members : layout.visible
        let ids = apps(destination, hidden: toHidden).map(\.id)
        guard let next = order.moving(id, toHidden: toHidden, before: anchor, in: ids) else { return }

        if !destination.contains(id) {
            stopPreparingMenus()
            guard let current = self.layout else { return }
            var members = current.members
            if toHidden { members.insert(id) } else { members.remove(id) }
            guard apply(current.changes(for: [id], showing: !toHidden), members: members) else { return }
        }
        order = next
    }

    func revealTemporarily(_ id: String, action: NativeAppMenu.Action,
                           selection: StatusMenuSnapshot.Selection? = nil) {
        stopPreparingMenus()
        guard let changes = layout?.revealChanges(for: id, replacing: revealedID),
              apply(changes, members: savedMembers) else { return }
        cancelReveal()
        revealedID = id
        let connection = menus.connection(for: id)
        connection?.listen { [weak self] in self?.endReveal(id) }
        let seconds = action == .showMenu ? 60 : NativeLayout.revealSeconds
        rehideTask = Task { [weak self] in
            let deadline = ContinuousClock.now + .seconds(seconds)
            if let connection {
                var opened = await NativeAppMenu.perform(action, for: id, app: connection.app)
                guard !Task.isCancelled else { return }
                connection.discover()
                if !opened, action == .showMenu, !connection.app.isTerminated {
                    // Some apps discard the menu when it closes. An explicit
                    // Open Menu request should leave their real menu open.
                    if MenuBarClick.permitted {
                        try? await Task.sleep(for: .milliseconds(450))
                        guard !Task.isCancelled, self?.revealedID == id else { return }
                        let button = MenuBarClick.locate(connection.app)
                        opened = await button?.rightClick() == true
                    }
                    if !opened, !Task.isCancelled { self?.explainRightClick(for: id) }
                }
                if opened, let selection, !Task.isCancelled, self?.revealedID == id {
                    await connection.invoke(selection)
                }
            }
            do {
                try await Task.sleep(until: deadline, clock: .continuous)
            } catch { return }
            self?.endReveal(id)
        }
    }

    private func explainRightClick(for id: String) {
        let panel = MenuHelpPanel(appName: LayoutApp(id: id).name) { [weak self] in
            self?.endReveal(id)
        }
        menuHelp = panel
        NSApp.activate()
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    private func endReveal(_ id: String) {
        guard revealedID == id, let layout else { return }
        cancelReveal()
        if !apply(layout.rehideChanges(for: id), members: savedMembers) {
            onRehideFailure?()
        }
    }

    private func cancelReveal() {
        if let revealedID { menus.stopListening(for: revealedID) }
        menuHelp?.orderOut(nil)
        menuHelp = nil
        rehideTask?.cancel()
        rehideTask = nil
        preparingID = nil
        revealedID = nil
    }

    @discardableResult
    func revealAll(forget: Bool) -> Bool {
        stopPreparingMenus()
        guard let layout else { return disabledByIce.isEmpty }
        guard apply(layout.changes(for: layout.members, showing: true), members: forget ? [] : savedMembers)
        else { return false }
        cancelReveal()
        return true
    }

    @discardableResult
    private func apply(_ changes: [String: Bool], members: Set<String>) -> Bool {
        guard let store, let layout else { return false }
        do {
            // Keep any already-published menu before macOS removes the icon.
            menus.discover(Set(changes.compactMap { $0.value ? nil : $0.key }))
            try store.apply(changes, expecting: layout.allowed)
            // Keep an expanded group separate from switches we actually turned off.
            disabledByIce = layout.hidden.subtracting(changes.keys).union(changes.keys.filter { changes[$0] == false })
            savedMembers = members
            update(try store.states())
            return true
        } catch {
            refresh()
            message = error.localizedDescription
            return false
        }
    }

    func disconnect() {
        guard revealAll(forget: true) else { return }
        defaults.removeObject(forKey: bookmarkKey)
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
        store = nil
        layout = nil
        didUpdate?()
    }
}
