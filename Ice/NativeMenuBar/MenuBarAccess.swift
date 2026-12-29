import AppKit

/// Let macOS grant access to just the settings file My Ice uses.
@MainActor
final class MenuBarAccess: NSObject, NSOpenSavePanelDelegate {
    private var activePanel: NSOpenPanel?

    static func accepts(_ url: URL) -> Bool {
        url.isFileURL && url.standardizedFileURL == MenuBarPreferences.file.standardizedFileURL
    }

    func present(onApproval: @escaping (URL) -> Void) {
        if let activePanel {
            activePanel.makeKeyAndOrderFront(nil)
            return
        }
        let panel = makePanel()
        activePanel = panel
        panel.begin { [weak self] response in
            guard let self, let panel = self.activePanel else { return }
            self.activePanel = nil
            guard response == .OK, let url = panel.url else { return }
            onApproval(url)
        }
    }

    func makePanel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.title = "Set Up My Ice"
        panel.message = "My Ice uses the selected Control Center settings file to show and hide menu bar icons. Click Allow Access to continue."
        panel.prompt = "Allow Access"
        panel.allowedContentTypes = [.propertyList]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canCreateDirectories = false
        panel.delegate = self
        // On macOS 27 a file URL selects the item. A folder URL plus
        // nameFieldStringValue leaves the confirmation button disabled.
        panel.directoryURL = MenuBarPreferences.file
        return panel
    }

    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        url.hasDirectoryPath || Self.accepts(url)
    }
}
