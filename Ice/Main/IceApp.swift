//
//  IceApp.swift
//  Ice
//

import SwiftUI

@main
enum IceApp {
    @MainActor
    static func main() {
        #if NATIVE_ONLY
        NativeIceDelegate.run()
        #else
        if #available(macOS 27, *) {
            NativeIceDelegate.run()
        } else {
            LegacyIceApp.main()
        }
        #endif
    }
}

#if !NATIVE_ONLY
private struct LegacyIceApp: App {
    @NSApplicationDelegateAdaptor var appDelegate: AppDelegate
    @ObservedObject var appState = AppState()

    init() {
        NSSplitViewItem.swizzle()
        MigrationManager.migrateAll(appState: appState)
        appDelegate.assignAppState(appState)
    }

    var body: some Scene {
        SettingsWindow(appState: appState)
        PermissionsWindow(appState: appState)
    }
}
#endif
