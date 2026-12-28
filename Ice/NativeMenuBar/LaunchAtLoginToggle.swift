import ServiceManagement
import SwiftUI

/// macOS owns the setting, including changes made outside My Ice.
struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        HStack {
            Toggle("Launch at Login", isOn: Binding(
                get: { status == .enabled || status == .requiresApproval },
                set: setRegistration
            ))
            .toggleStyle(.switch)
            .controlSize(.small)

            if status == .requiresApproval {
                Button("Approve in Login Items…") {
                    SMAppService.openSystemSettingsLoginItems()
                }
                .buttonStyle(.link)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
        .alert("Couldn’t change Launch at Login", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func setRegistration(_ enabled: Bool) {
        let service = SMAppService.mainApp
        defer { status = service.status }
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
