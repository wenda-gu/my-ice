import SwiftUI

struct NativeLayoutView: View {
    @ObservedObject var manager: NativeMenuBarManager

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let layout = manager.layout {
                HStack {
                    Text("Menu Bar Layout").font(.largeTitle.bold())
                    Spacer()
                    Picker("Menu bar icon", selection: $manager.iconName) {
                        ForEach(ControlItemImageSet.userSelectableIceIcons, id: \.name) { icon in
                            if let image = NativeMenuBarIcon.image(for: icon.name, collapsed: !layout.hidden.isEmpty) {
                                Image(nsImage: image)
                                    .renderingMode(.template)
                                    .accessibilityLabel(icon.name.rawValue)
                                    .help(icon.name.rawValue)
                                    .tag(icon.name)
                            }
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    Button("Refresh", systemImage: "arrow.clockwise", action: manager.refresh)
                        .help("Reload apps and visibility from macOS without clearing your Hidden group.")
                }
                if let message = manager.message {
                    HStack {
                        Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Reconnect…", action: manager.requestMenuBarAccess)
                    }
                }
                LayoutGroups(
                    hidden: manager.apps(layout.members, hidden: true),
                    visible: manager.apps(layout.visible, hidden: false),
                    showingHidden: layout.hidden.isEmpty && !layout.members.isEmpty,
                    move: manager.move
                )
                AdvancedLayoutSettings(manager: manager, hasMembers: !layout.members.isEmpty)
            } else {
                MenuBarSetup(message: manager.message, connect: manager.requestMenuBarAccess)
            }
            Divider()
            HStack {
                LaunchAtLoginToggle()
                Spacer()
                Button("Menu Bar Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                Button("Quit My Ice") { NSApp.terminate(nil) }
            }
        }
        .padding(24)
        .frame(minWidth: 600, minHeight: 540)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            manager.refresh()
        }
    }
}

private struct MenuBarSetup: View {
    let message: String?
    let connect: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 88, height: 88)
            Text("Organize your menu bar").font(.largeTitle.bold())
            Text("My Ice needs access to one Control Center settings file to show and hide app icons.")
                .font(.title3)
            Text("My Ice selects the file for you. Click **Allow Access** in the next window.")
            if let message {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            Button("Connect Menu Bar…", action: connect)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 400)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TileFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct LayoutGroups: View {
    let hidden: [LayoutApp]
    let visible: [LayoutApp]
    let showingHidden: Bool
    let move: (String, Bool, String?) -> Void

    @GestureState private var drag: (app: LayoutApp, point: CGPoint)?
    @State private var hiddenFrame = CGRect.zero
    @State private var visibleFrame = CGRect.zero
    @State private var frames: [String: CGRect] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            group(showingHidden ? "Hidden (shown)" : "Hidden", apps: hidden, hidden: true)
                .frame(maxHeight: hidden.count <= 5 ? 110 : 205)
            group("Visible", apps: visible, hidden: false)
        }
        .onPreferenceChange(TileFrames.self) { frames = $0 }
        .coordinateSpace(name: "layout")
        .overlay(alignment: .topLeading) {
            if let drag {
                Image(nsImage: drag.app.icon).resizable().frame(width: 38, height: 38)
                    .shadow(radius: 4).position(drag.point).allowsHitTesting(false)
            }
        }
    }

    private func group(_ title: String, apps: [LayoutApp], hidden: Bool) -> some View {
        let frame = hidden ? hiddenFrame : visibleFrame
        let target = drag.flatMap { frame.contains($0.point) ? $0 : nil }
        let drop = target.flatMap { LayoutDrop(at: $0.point, dragging: $0.app.id, ids: apps.map(\.id), frames: frames) }
        return IceGroupBox("\(title) · \(apps.count)") {
            ScrollView {
                if apps.isEmpty {
                    Text(hidden ? "Drop an app here to hide it" : "Drop an app here to show it")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 62)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88))], spacing: 10) {
                        ForEach(apps) { app in
                            tile(app, hidden: hidden)
                                .overlay(alignment: drop?.after == true ? .trailing : .leading) {
                                    if let drop, drop.marker == app.id {
                                        Capsule().fill(.tint).frame(width: 3, height: 54)
                                            .allowsHitTesting(false)
                                    }
                                }
                        }
                    }
                }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("layout")) } action: { frame in
            if hidden { hiddenFrame = frame } else { visibleFrame = frame }
        }
        .overlay {
            if let target, !apps.contains(where: { $0.id == target.app.id }) {
                RoundedRectangle(cornerRadius: 8).stroke(.tint, lineWidth: 2).allowsHitTesting(false)
            }
        }
    }

    private func tile(_ app: LayoutApp, hidden: Bool) -> some View {
        let toggle = { move(app.id, !hidden, nil) }
        return VStack(spacing: 5) {
            Image(nsImage: app.icon).resizable().frame(width: 32, height: 32)
            Text(app.name).font(.caption).lineLimit(1).truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, minHeight: 62)
        .contentShape(Rectangle())
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: TileFrames.self, value: [app.id: proxy.frame(in: .named("layout"))])
            }
        }
        .opacity(drag?.app.id == app.id ? 0.4 : 1)
        .help("Drag to reorder or click to \(hidden ? "show" : "hide") \(app.name)\n\(app.id)")
        .gesture(
            DragGesture(minimumDistance: 5, coordinateSpace: .named("layout"))
                .updating($drag) { value, state, _ in state = (app, value.location) }
                .onEnded { value in
                    let point = value.location
                    let toHidden = hiddenFrame.contains(point)
                    guard toHidden || visibleFrame.contains(point) else { return }
                    let ids = (toHidden ? self.hidden : visible).map(\.id)
                    let drop = LayoutDrop(at: point, dragging: app.id, ids: ids, frames: frames)
                    guard ids.isEmpty || drop != nil else { return }
                    move(app.id, toHidden, drop?.before)
                }
                .exclusively(before: TapGesture().onEnded { toggle() })
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
    }
}

private struct AdvancedLayoutSettings: View {
    @ObservedObject var manager: NativeMenuBarManager
    let hasMembers: Bool
    @State private var expanded = false
    @State private var confirmRestore = false
    @State private var confirmDisconnect = false

    var body: some View {
        DisclosureGroup("Advanced", isExpanded: $expanded) {
            HStack {
                if #available(macOS 27.3, *), !MenuBarClick.permitted {
                    Button("Request Access…") { MenuBarClick.requestAccess() }
                        .help("Allow My Ice to open hidden apps’ menus automatically.")
                }
                Spacer()
                Button("Restore All…") { confirmRestore = true }
                    .disabled(!hasMembers)
                    .alert("Restore all icons and clear the Hidden group?", isPresented: $confirmRestore) {
                        Button("Cancel", role: .cancel) { }
                            .keyboardShortcut(.defaultAction)
                        Button("Restore All", role: .destructive) {
                            if manager.revealAll(forget: true) { expanded = false }
                        }
                    } message: {
                        Text("My Ice will show the icons it hid and clear your saved group. You’ll stay connected, but you’ll need to rebuild the group by hand.")
                    }
                Button("Disconnect…") { confirmDisconnect = true }
                    .alert("Disconnect My Ice from Menu Bar Controls?", isPresented: $confirmDisconnect) {
                        Button("Cancel", role: .cancel) { }
                            .keyboardShortcut(.defaultAction)
                        Button("Disconnect", role: .destructive) { manager.disconnect() }
                    } message: {
                        Text("My Ice will show the icons it hid, clear your saved group and forget access to Menu Bar Controls. You’ll need to reconnect and rebuild your group.")
                    }
            }
            .padding(.top, 6)
        }
    }
}

struct LayoutApp: Identifiable {
    let id: String
    let name: String
    let icon: NSImage

    @MainActor
    init(id: String) {
        self.id = id
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            name = (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            name = id
            icon = NSWorkspace.shared.icon(for: .application)
        }
    }
}
