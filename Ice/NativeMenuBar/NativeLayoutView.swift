import SwiftUI

struct NativeLayoutView: View {
    @ObservedObject var manager: NativeMenuBarManager
    @GestureState private var drag: (app: LayoutApp, point: CGPoint)?
    @State private var hiddenFrame = CGRect.zero
    @State private var visibleFrame = CGRect.zero

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Menu Bar Layout").font(.largeTitle.bold())
                Spacer()
                Picker("Menu bar icon", selection: $manager.iconName) {
                    ForEach(ControlItemImageSet.userSelectableIceIcons, id: \.name) { icon in
                        if let image = NativeMenuBarIcon.image(for: icon.name, collapsed: manager.layout?.hidden.isEmpty == false) {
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
                if manager.layout != nil {
                    Button("Refresh", systemImage: "arrow.clockwise", action: manager.refresh)
                        .help("Reload apps and visibility from macOS without clearing your Hidden group.")
                }
            }
            if let message = manager.message {
                HStack {
                    Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    if manager.layout != nil {
                        Button("Reconnect…", action: manager.chooseFile)
                    }
                }
            }
            if let layout = manager.layout {
                group(layout.hidden.isEmpty && !layout.members.isEmpty ? "Hidden (shown)" : "Hidden", ids: layout.members, hidden: true)
                    .frame(maxHeight: layout.members.count <= 5 ? 110 : 205)
                group("Visible", ids: layout.visible, hidden: false)
                AdvancedLayoutSettings(manager: manager, hasMembers: !layout.members.isEmpty)
            } else {
                Spacer()
                VStack(spacing: 14) {
                    Image(systemName: "menubar.rectangle").font(.system(size: 44)).foregroundStyle(.tint)
                    Text("Connect Menu Bar Controls").font(.title2.bold())
                    Text(MenuBarPreferences.file.lastPathComponent).font(.body.monospaced())
                    Button("Choose File…", action: manager.chooseFile)
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
                .multilineTextAlignment(.center).frame(maxWidth: 445).frame(maxWidth: .infinity)
                Spacer()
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
        .coordinateSpace(name: "layout")
        .overlay(alignment: .topLeading) {
            if let drag {
                Image(nsImage: drag.app.icon).resizable().frame(width: 38, height: 38)
                    .shadow(radius: 4).position(drag.point).allowsHitTesting(false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            manager.refresh()
        }
    }

    private func group(_ title: String, ids: Set<String>, hidden: Bool) -> some View {
        let apps = ids.map(LayoutApp.init).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return IceGroupBox("\(title) · \(ids.count)") {
            ScrollView {
                if apps.isEmpty {
                    Text(hidden ? "Drop an app here to hide it" : "No other enabled apps found")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 62)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88))], spacing: 10) {
                        ForEach(apps) { app in
                            tile(app, hidden: hidden)
                        }
                    }
                }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("layout")) } action: { frame in
            if hidden { hiddenFrame = frame } else { visibleFrame = frame }
        }
        .overlay {
            if let drag, !ids.contains(drag.app.id), (hidden ? hiddenFrame : visibleFrame).contains(drag.point) {
                RoundedRectangle(cornerRadius: 8).stroke(.tint, lineWidth: 2).allowsHitTesting(false)
            }
        }
    }

    private func tile(_ app: LayoutApp, hidden: Bool) -> some View {
        let move = { manager.move(app.id, toHidden: !hidden) }
        return VStack(spacing: 5) {
            Image(nsImage: app.icon).resizable().frame(width: 32, height: 32)
            Text(app.name).font(.caption).lineLimit(1).truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, minHeight: 62)
        .contentShape(Rectangle())
        .opacity(drag?.app.id == app.id ? 0.4 : 1)
        .help("\(hidden ? "Show" : "Hide") \(app.name)\n\(app.id)")
        .gesture(
            DragGesture(minimumDistance: 5, coordinateSpace: .named("layout"))
                .updating($drag) { value, state, _ in state = (app, value.location) }
                .onEnded { value in
                    if (hidden ? visibleFrame : hiddenFrame).contains(value.location) { move() }
                }
                .exclusively(before: TapGesture().onEnded { move() })
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { move() }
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
                        Text("My Ice will show the icons it hid, clear your saved group and forget the Control Center file. To manage icons again, you’ll need to choose the file and rebuild your group.")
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
