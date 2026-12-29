import AppKit

/// Let macOS grant access to just the settings file My Ice uses.
@MainActor
final class MenuBarAccess: NSObject, NSOpenSavePanelDelegate {
    static func accepts(_ url: URL) -> Bool {
        url.isFileURL && url.standardizedFileURL == MenuBarPreferences.file.standardizedFileURL
    }

    func makePanel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.title = "Menu Bar Controls"
        panel.message = "Click Allow Access so My Ice can show and hide app icons in your menu bar."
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
