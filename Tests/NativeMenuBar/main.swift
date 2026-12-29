import AppKit
import ApplicationServices

func encode(_ value: Any) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
}

func expectFailure(_ expected: TrackedApplications.Failure, _ action: () throws -> Void) throws {
    do {
        try action()
        fatalError("Expected \(expected)")
    } catch let error as TrackedApplications.Failure {
        precondition(error == expected)
    }
}

let host = ["bundle": ["_0": "app.test"]]
let other = ["bundle": ["_0": "app.off"]]
let path = ["path": ["_0": "/Some/Helper"]]
let record: [String: Any] = [
    "location": host, "isAllowed": true, "menuItemLocations": [host, other], "futureField": 7
]
let pairs: [Any] = [
    host, record, other, ["location": other, "isAllowed": false],
    path, ["location": path, "isAllowed": true]
]
let data = try encode(pairs)
let initial = try TrackedApplications(data: data)
precondition(initial.allowed == ["app.test": true, "app.off": false])
let hidden = try initial.encoding(["app.test": false])
let restored = try TrackedApplications(data: hidden).encoding(["app.test": true])
let result = try PropertyListSerialization.propertyList(from: restored, format: nil) as? NSArray
precondition(result?.isEqual(to: pairs) == true, "Round trip changed unrelated fields")
try expectFailure(.conflict) { _ = try initial.encoding(["unknown": false]) }
for malformed: [Any] in [[host], [host, record, host, record], [other, record], [host, ["isAllowed": true]],
                         [host, ["location": host, "isAllowed": 1]]] {
    try expectFailure(.format) { _ = try TrackedApplications(data: encode(malformed)) }
}

let allIDs: Set<String> = ["ice", "app.off", "app.test", "gone"]
let expanded = NativeLayout(allowed: ["ice": true, "app.off": false, "app.test": true],
                            members: allIDs, disabledByIce: [], ownID: "ice")
precondition(expanded.members == ["app.test"] && expanded.hidden.isEmpty)
let collapse = expanded.changes(for: allIDs, showing: false)
precondition(collapse == ["app.test": false])
let collapsed = NativeLayout(allowed: ["ice": true, "app.off": false, "app.test": false],
                             members: allIDs, disabledByIce: ["app.test"], ownID: "ice")
precondition(collapsed.changes(for: allIDs, showing: true) == ["app.test": true])
precondition(collapsed.visible.isEmpty)
let external = NativeLayout(allowed: ["app.test": false], members: ["app.test"], disabledByIce: [], ownID: "ice")
precondition(external.changes(for: allIDs, showing: true).isEmpty)

// A single move must leave the rest of a mixed group untouched.
let mixed = NativeLayout(
    allowed: ["ice": true, "first": false, "second": false, "other": true, "external": false],
    members: ["first", "second"], disabledByIce: ["first", "second"], ownID: "ice"
)
precondition(mixed.visible == ["other"])
precondition(mixed.changes(for: ["first"], showing: true) == ["first": true])
precondition(mixed.changes(for: mixed.members, showing: true) == ["first": true, "second": true])
precondition(mixed.changes(for: ["ice", "external"], showing: false).isEmpty)

// Launch always collapses the saved group. Never toggle an already hidden group open.
precondition(expanded.startupChanges == ["app.test": false])
precondition(collapsed.startupChanges.isEmpty)
precondition(external.startupChanges.isEmpty)
precondition(mixed.startupChanges.isEmpty)
let partiallyShown = NativeLayout(
    allowed: ["ice": true, "first": false, "second": true, "other": true, "external": false],
    members: ["first", "second", "ice", "gone", "external"], disabledByIce: ["first"], ownID: "ice"
)
precondition(partiallyShown.startupChanges == ["second": false])
let empty = NativeLayout(allowed: ["other": true], members: [], disabledByIce: [], ownID: "ice")
precondition(empty.startupChanges.isEmpty)
print("Passed startup collapse and already-hidden group checks")

// Opening the panel is read-only. Only a selection can reveal a managed app.
precondition(mixed.revealChanges(for: "first", replacing: nil) == ["first": true])
precondition(partiallyShown.revealChanges(for: "first", replacing: "second") == ["first": true, "second": false])
precondition(partiallyShown.revealChanges(for: "second", replacing: "second") == [:])
precondition(partiallyShown.revealChanges(for: "second", replacing: nil) == nil)
precondition(partiallyShown.revealChanges(for: "first", replacing: "other") == ["first": true])
precondition(partiallyShown.rehideChanges(for: "second") == ["second": false])
precondition(partiallyShown.rehideChanges(for: "first").isEmpty)
for id in ["ice", "external", "other", "gone"] {
    precondition(partiallyShown.revealChanges(for: id, replacing: "second") == nil)
    precondition(partiallyShown.rehideChanges(for: id).isEmpty)
}
let movedOut = NativeLayout(allowed: partiallyShown.allowed, members: ["first"], disabledByIce: ["first"], ownID: "ice")
precondition(movedOut.rehideChanges(for: "second").isEmpty)
precondition(movedOut.revealChanges(for: "second", replacing: "second") == nil)
print("Passed individual reveal, replacement and automatic re-hide checks")

// The dropdown is a live subset of the saved group, including our own timed reveal.
let running: Set<String> = ["ice", "first", "external", "other", "gone"]
precondition(mixed.panelIDs(running: running, revealedID: nil) == ["first"])
precondition(mixed.panelIDs(running: [], revealedID: nil).isEmpty)
precondition(partiallyShown.panelIDs(running: ["first", "second"], revealedID: nil) == ["first"])
precondition(partiallyShown.panelIDs(running: ["first", "second"], revealedID: "second") == ["first", "second"])
precondition(movedOut.panelIDs(running: ["second"], revealedID: "second").isEmpty)
precondition(NativeAppMenu.Action.press.accessibilityAction == kAXPressAction)
precondition(NativeAppMenu.Action.showMenu.accessibilityAction == kAXShowMenuAction)
precondition(!NativeAppMenu.hasAccess(to: ""))
if #available(macOS 27.3, *) {
    precondition(!NativeAppMenu.checkAccess(to: [], prompt: false))
    precondition(!NativeAppMenu.checkAccess(to: ["first", kAXTrustedCheckTargetAllApplications as String], prompt: false))
} else {
    precondition(NativeAppMenu.hasAccess(to: "test.myice.app") == AXIsProcessTrusted())
}
print("Passed running-app filters and separate primary and context actions")

// Exercise the real preference API against an isolated temporary domain.
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: directory) }
let url = directory.appendingPathComponent("test.plist")
// Seed via the daemon too. A raw file write can race its initial domain load.
let domain = url.deletingPathExtension().path as CFString
CFPreferencesSetAppValue("trackedApplications" as CFString, data as CFData, domain)
CFPreferencesSetAppValue("unrelated" as CFString, "preserved" as CFString, domain)
precondition(CFPreferencesAppSynchronize(domain))
let store = MenuBarPreferences(url: url)
let snapshot = try store.states()
try store.apply(expanded.startupChanges, expecting: snapshot)
let after = try store.states()
precondition(after["app.test"] == false)
try expectFailure(.conflict) { try store.apply(collapse, expecting: snapshot) }
try store.apply(["app.test": true], expecting: after)
let final = try store.states()
precondition(final == snapshot)
let outer = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
precondition(outer?["unrelated"] as? String == "preserved")
print("Passed menu bar membership, parsing, conflict, isolation and restore checks")

// Icon changes must be independent of the saved group and its visibility.
let suite = "MyIceTests." + UUID().uuidString
let preferences = UserDefaults(suiteName: suite)!
defer { preferences.removePersistentDomain(forName: suite) }
preferences.set(["app.test"], forKey: "HiddenApplications")
preferences.set(["app.test"], forKey: "DisabledByMyIce")
let initialIcon = NativeMenuBarIcon.load(from: preferences)
precondition(initialIcon == .dot)
precondition(NativeMenuBarIcon.source(for: initialIcon, collapsed: true) == .catalog("DotFill"))
precondition(NativeMenuBarIcon.source(for: initialIcon, collapsed: false) == .catalog("DotStroke"))
precondition(NativeMenuBarIcon.source(for: .iceCube, collapsed: true) == .catalog("IceCubeFill"))
precondition(NativeMenuBarIcon.source(for: .iceCube, collapsed: false) == .catalog("IceCubeStroke"))
for icon in ControlItemImageSet.userSelectableIceIcons {
    NativeMenuBarIcon.save(icon.name, to: preferences)
    precondition(NativeMenuBarIcon.load(from: preferences) == icon.name)
    for collapsed in [true, false] {
        switch NativeMenuBarIcon.source(for: icon.name, collapsed: collapsed) {
        case .catalog(let name):
            let path = "Ice/Assets.xcassets/ControlItemImages/\(icon.name.rawValue.replacingOccurrences(of: " ", with: ""))/\(name).imageset/\(name).png"
            precondition(FileManager.default.fileExists(atPath: path))
        case .symbol:
            MainActor.assumeIsolated {
                precondition(NativeMenuBarIcon.image(for: icon.name, collapsed: collapsed) != nil)
            }
        default:
            fatalError("Unexpected icon source")
        }
    }
}
preferences.set("unknown", forKey: "MenuBarIcon")
precondition(NativeMenuBarIcon.load(from: preferences) == .dot)
precondition(preferences.stringArray(forKey: "HiddenApplications") == ["app.test"])
precondition(preferences.stringArray(forKey: "DisabledByMyIce") == ["app.test"])
print("Passed icon selection, persistence, resources and fallback checks")

// A wrapped grid uses the same insertion slot for the marker and the move.
let tiles = ["a", "b", "c", "d", "e"]
let frames = Dictionary(uniqueKeysWithValues: tiles.enumerated().map { index, id in
    (id, CGRect(x: index % 3 * 100, y: index / 3 * 72, width: 90, height: 62))
})
func drop(_ x: CGFloat, _ y: CGFloat, dragging id: String = "a") -> LayoutDrop {
    LayoutDrop(at: CGPoint(x: x, y: y), dragging: id, ids: tiles, frames: frames)!
}
precondition(drop(20, 30).before == "a" && !drop(20, 30).after)
precondition(drop(80, 30).marker == "a" && drop(80, 30).before == "b")
precondition(drop(280, 30).after && drop(280, 30).before == "d")
precondition(drop(10, 80).before == "d")
precondition(drop(145, 30, dragging: "a").before == "c")
precondition(drop(145, 30, dragging: "c").before == "b")
precondition(drop(280, 90).marker == "e" && drop(280, 90).before == nil)
precondition(drop(10, 240).before == nil)
precondition(LayoutDrop(at: .zero, dragging: "a", ids: [], frames: frames) == nil)

var order = LayoutOrder(defaults: preferences)
precondition(order.ordered(tiles, hidden: true) == tiles)
precondition(order.moving("a", toHidden: true, before: "a", in: tiles) == nil)
precondition(order.moving("a", toHidden: true, before: "b", in: tiles) == nil)
precondition(order.moving("a", toHidden: true, before: "gone", in: tiles) == nil)
order = order.moving("a", toHidden: true, before: drop(10, 80).before, in: tiles)!
order = order.moving("z", toHidden: false, before: "x", in: ["x", "y", "z"])!
order.save(to: preferences)
let reloaded = LayoutOrder(defaults: preferences)
precondition(reloaded.ordered(tiles, hidden: true) == ["b", "c", "a", "d", "e"])
precondition(reloaded.ordered(["x", "y", "z"], hidden: false) == ["z", "x", "y"])
precondition(reloaded.ordered(["a", "c"], hidden: true) == ["c", "a"])
precondition(reloaded.ordered(["a", "b", "new"], hidden: true) == ["b", "a", "new"])
let transferred = reloaded.moving("a", toHidden: false, before: "y", in: ["z", "x", "y"])!
precondition(transferred.ordered(["a", "x", "y", "z"], hidden: false) == ["z", "x", "a", "y"])
precondition(transferred.ordered(["b", "c", "d", "e"], hidden: true) == ["b", "c", "d", "e"])
precondition(order.moving("x", toHidden: true, before: nil, in: []) != nil)
precondition(preferences.stringArray(forKey: "HiddenApplications") == ["app.test"])
precondition(preferences.stringArray(forKey: "DisabledByMyIce") == ["app.test"])
print("Passed layout drop positions, independent saved orders and dropdown filtering checks")

MainActor.assumeIsolated {
    _ = NSApplication.shared
    // Setup should open on the exact file and never accept a sibling or folder.
    let access = MenuBarAccess()
    let prompt = access.makePanel()
    let target = MenuBarPreferences.file
    let folder = target.deletingLastPathComponent()
    precondition(prompt.directoryURL?.standardizedFileURL == target.standardizedFileURL)
    precondition(prompt.canChooseFiles && !prompt.canChooseDirectories && !prompt.allowsMultipleSelection)
    precondition(prompt.prompt == "Allow Access" && prompt.delegate === access)
    precondition(access.panel(prompt, shouldEnable: target) && MenuBarAccess.accepts(target))
    precondition(!access.panel(prompt, shouldEnable: folder.appendingPathComponent("other.plist")))
    precondition(!MenuBarAccess.accepts(folder))
    let unrelated = directory.appendingPathComponent(target.lastPathComponent)
    precondition(!MenuBarAccess.accepts(unrelated))
    // Reject a mismatched selection before reading or saving any bookmark.
    let unconnected = NativeMenuBarManager()
    do {
        try unconnected.connect(unrelated)
        fatalError("Accepted an unrelated settings file")
    } catch TrackedApplications.Failure.unreadable {
        precondition(unconnected.layout == nil)
    } catch {
        fatalError("Unexpected setup error: \(error)")
    }
    print("Passed preselected menu bar access and unrelated file rejection checks")

    // Manual connection needs a readable, nonmodal prompt while the other app has focus.
    for name in ["Cat Cursor", "An App With a Much Longer Menu Bar Name"] {
        var cancelled = false
        let help = MenuHelpPanel(appName: name) { cancelled = true }
        precondition(!help.hidesOnDeactivate)
        let content = help.contentView!
        content.layoutSubtreeIfNeeded()
        let labels = content.subviews.compactMap { $0 as? NSTextField }
        precondition(labels.contains { $0.stringValue.contains(name) })
        precondition(labels.contains { $0.stringValue.contains("Escape") })
        for label in labels {
            precondition(!label.isHidden && content.bounds.contains(label.frame))
            var bounds = label.bounds
            bounds.size.height = .greatestFiniteMagnitude
            precondition(label.bounds.height >= label.cell!.cellSize(forBounds: bounds).height)
        }
        let buttons = content.subviews.compactMap { $0 as? NSButton }
        precondition(buttons.map(\.title) == ["Cancel"])
        precondition(buttons[0].keyEquivalent == "\u{1b}" && !cancelled)
        buttons[0].performClick(nil)
        precondition(cancelled)
    }
    print("Passed right-click prompt text layout and Cancel button checks")

    // The custom primary action must not suppress AppKit's menu selection.
    let panel = NativePanel(manager: NativeMenuBarManager(), showSettings: {})
    // Startup clicks are restricted to exact status button owners and plausible
    // frames at the top of the display. Never accept a window or an offscreen icon.
    let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
    let iconFrame = CGRect(x: 944, y: 0, width: 28, height: 33)
    precondition(MenuBarClick.validFrame(iconFrame, display: screen))
    precondition(!MenuBarClick.validFrame(iconFrame.offsetBy(dx: 0, dy: 120), display: screen))
    precondition(!MenuBarClick.validFrame(iconFrame.offsetBy(dx: -1000, dy: 0), display: screen))
    precondition(!MenuBarClick.validFrame(.zero, display: screen))
    precondition(!MenuBarClick.validFrame(CGRect(x: 0, y: 0, width: 1470, height: 33), display: screen))
    precondition(MenuBarClick.matches(owner: 24, target: 24, role: kAXButtonRole))
    precondition(!MenuBarClick.matches(owner: 25, target: 24, role: kAXButtonRole))
    precondition(!MenuBarClick.matches(owner: 24, target: 24, role: kAXApplicationRole))
    precondition(!MenuBarClick.matches(owner: 0, target: 0, role: kAXButtonRole))

    // Ask only for unapproved, running members. Declined and previously
    // approved targets should not trigger repeated requests.
    let members: Set<String> = ["allowed", "declined", "new", "stopped"]
    let active: Set<String> = ["allowed", "declined", "new", "outside"]
    precondition(StatusMenuConnections.pendingRequests(running: active, members: members,
        considered: ["declined"], allowed: ["allowed"]) == ["new"])
    precondition(StatusMenuConnections.pendingRequests(running: active, members: members,
        considered: active, allowed: []).isEmpty)
    precondition(StatusMenuConnections.pendingRequests(running: active.union(["stopped"]), members: members,
        considered: active, allowed: []) == ["stopped"])
    precondition(StatusMenuConnections.pendingRequests(running: active, members: [],
        considered: [], allowed: []).isEmpty)

    // Before per-app control, the first running member triggers a single
    // request across refreshes, different apps and subsequent launches.
    let controlSuite = "MyIceMenuTests." + UUID().uuidString
    let controlDefaults = UserDefaults(suiteName: controlSuite)!
    defer { controlDefaults.removePersistentDomain(forName: controlSuite) }
    precondition(!StatusMenuConnections.needsInitialSystemRequest(targets: [], trusted: false, defaults: controlDefaults))
    precondition(StatusMenuConnections.needsInitialSystemRequest(targets: ["first"], trusted: false, defaults: controlDefaults))
    precondition(!StatusMenuConnections.needsInitialSystemRequest(targets: ["second"], trusted: false,
                                                                  defaults: UserDefaults(suiteName: controlSuite)!))
    controlDefaults.removePersistentDomain(forName: controlSuite)
    precondition(!StatusMenuConnections.needsInitialSystemRequest(targets: ["first"], trusted: true, defaults: controlDefaults))
    precondition(!StatusMenuConnections.needsInitialSystemRequest(targets: ["first"], trusted: false, defaults: controlDefaults))
    print("Passed one-time system menu access request, preapproval and revocation checks")

    // A transient status menu can be rendered after the app discards its AX
    // objects. A stale selection must never run a different command.
    let open = StatusMenuSnapshot.Row.command("Open", enabled: true, checked: false)
    let paused = StatusMenuSnapshot.Row.command("Pause", enabled: true, checked: true)
    let disabled = StatusMenuSnapshot.Row.command("Unavailable", enabled: false, checked: false)
    let snapshot = StatusMenuSnapshot(rows: [open, .separator, paused, disabled])
    let transient = NSMenu()
    transient.autoenablesItems = false
    var picked: StatusMenuSnapshot.Selection?
    snapshot.populate(transient) { picked = $0 }
    precondition(picked == nil && transient.items.count == 4)
    precondition(transient.items[0].title == "Open" && transient.items[1].isSeparatorItem)
    precondition(transient.items[2].state == .on && !transient.items[3].isEnabled)
    transient.performActionForItem(at: 2)
    guard let picked else { fatalError("Missing command") }
    precondition(picked.index == 2 && picked.matches(snapshot))
    precondition(!picked.matches(.init(rows: [paused, .separator, open, disabled])))
    precondition(!picked.matches(.init(rows: [open, .separator, .command("Quit", enabled: true, checked: true), disabled])))
    precondition(!picked.matches(.init(rows: [open, .separator, .command("Pause", enabled: true, checked: false), disabled])))
    precondition(!picked.matches(.init(rows: [open])))
    for index in [-1, 1, 3, 4] {
        precondition(!StatusMenuSnapshot.Selection(snapshot: snapshot, index: index).matches(snapshot))
    }
    let duplicate = StatusMenuSnapshot(rows: [open, open])
    precondition(!StatusMenuSnapshot.Selection(snapshot: duplicate, index: 0).matches(duplicate))
    print("Passed transient menu rendering and stale command rejection checks")

    // A menu-open notification from a different part of Cat Cursor must
    // never be mistaken for its status menu.
    precondition(StatusMenuConnection.matchesCatCursorCommands(["Open Cat Cursor", "Pause (normal pointer)", "", "Quit"]))
    precondition(StatusMenuConnection.matchesCatCursorCommands(["Open Cat Cursor", "Resume", "", "Quit"]))
    precondition(!StatusMenuConnection.matchesCatCursorCommands(["About Cat Cursor", "Services", "Quit Cat Cursor"]))
    precondition(!StatusMenuConnection.matchesCatCursorCommands(["Open Cat Cursor", "Quit"]))
    precondition(!StatusMenuConnection.matchesCatCursorCommands([]))
    let catMenu = NSMenu(title: "Cat Cursor")
    catMenu.identifier = .init("com.catcursor.mac")
    // Menu inspection must never initiate a timed reveal.
    let manager = NativeMenuBarManager()
    let inspector = NativePanel(manager: manager, showSettings: {})
    inspector.menuNeedsUpdate(catMenu)
    let delegate: NSMenuDelegate = inspector
    delegate.menuWillOpen?(catMenu)
    delegate.menuDidClose?(catMenu)
    precondition(manager.revealedID == nil)
    precondition(!catMenu.items.isEmpty)
    precondition(!catMenu.items.contains { ["Show Icon Only", "Connect Menu…"].contains($0.title) })
    let otherMenu = NSMenu(title: "Other")
    otherMenu.identifier = .init("test.myice.missing")
    inspector.menuNeedsUpdate(otherMenu)
    precondition(otherMenu.items.count == 1)
    precondition(otherMenu.items.first?.isEnabled == true && otherMenu.items.first?.action != nil)
    if #available(macOS 27.3, *) {
        precondition(otherMenu.items.first?.title == "Allow Control of Other…")
    } else {
        precondition(otherMenu.items.first?.title == "Retry Menu Access…")
        precondition(MenuBarClick.permitted == (AXIsProcessTrusted() && CGPreflightPostEventAccess()))
    }
    precondition(manager.revealedID == nil)

    let menu = NSMenu()
    var presses = 0
    let rows = ["first", "second"].map { id in
        let row = AppRow(app: LayoutApp(id: "test.myice.\(id)")) { presses += 1 }
        let item = NSMenuItem(title: id, action: nil, keyEquivalent: "")
        item.view = row
        item.submenu = NSMenu(title: id)
        menu.addItem(item)
        return row
    }
    precondition(!rows[0].isHighlighted && !rows[1].isHighlighted)
    panel.menu(menu, willHighlight: menu.items[0])
    precondition(rows[0].isHighlighted && !rows[1].isHighlighted)
    panel.menu(menu, willHighlight: menu.items[1])
    precondition(!rows[0].isHighlighted && rows[1].isHighlighted)
    panel.menu(menu.items[1].submenu!, willHighlight: nil)
    precondition(rows[1].isHighlighted)
    panel.menu(menu, willHighlight: nil)
    precondition(!rows[0].isHighlighted && !rows[1].isHighlighted && presses == 0)

    // Simulate an embedded image resource with unrelated bytes on either side.
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 44, pixelsHigh: 44,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let png = bitmap.representation(using: .png, properties: [:])!
    let data = Data(repeating: 7, count: 80) + png + Data([9, 10])
    let icon = NativeStatusArtwork.artCraftTemplate(in: data)
    precondition(icon?.isTemplate == true && icon?.representations.first?.pixelsWide == 44)
    precondition(NativeStatusArtwork.artCraftTemplate(in: png.dropLast()) == nil)
    precondition(NativeStatusArtwork.artCraftTemplate(in: Data()) == nil)
    precondition(NativeStatusArtwork.image(for: "test.myice.missing") == nil)

    // Layout tiles and drag previews keep the Finder icon even when a
    // separate status image is available for the dropdown.
    for id in ["com.apple.finder", "com.catcursor.mac", "com.electron.ollama", "com.tencent.qq"] {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
        let expected = NSWorkspace.shared.icon(forFile: url.path).tiffRepresentation
        precondition(expected != nil && LayoutApp(id: id).icon.tiffRepresentation == expected, id)
    }
}
print("Passed automatic permission selection, menu highlight, submenu tracking, layout icon and status artwork checks")
