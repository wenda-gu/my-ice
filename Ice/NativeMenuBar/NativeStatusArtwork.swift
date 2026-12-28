import AppKit

/// Use the installed app's own artwork without capturing the screen.
@MainActor
enum NativeStatusArtwork {
    static func image(for id: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
              let bundle = Bundle(url: url), let resources = bundle.resourceURL else { return nil }
        let names: [String]
        switch id {
        case "ai.storyteller.artcraft-launcher":
            return artCraftIcon
        case "com.catcursor.mac":
            // Finder adds a background. The original icon has the transparent
            // outline and colored eyes used by the status item.
            return NSImage(contentsOf: resources.appendingPathComponent("icon.icns"))
        case "com.bytedance.picoconnectpcswan.desktop":
            names = ["icon-templates/iconTemplate"]
        case "com.electron.ollama":
            names = ["ollamaDark", "ollama"]
        case "com.tencent.qq":
            names = ["app/resource/QQlogoTemplate"]
        default:
            names = ["MenuBarIconTemplate", "StatusBarIconTemplate", "TrayIconTemplate",
                     "MenuBarIcon", "StatusBarIcon", "TrayIcon"]
        }
        for name in names {
            for suffix in ["@3x.png", "@2x.png", ".png", ".pdf"] {
                let path = resources.appendingPathComponent(name + suffix)
                guard FileManager.default.fileExists(atPath: path.path),
                      let image = NSImage(contentsOf: path) else { continue }
                image.isTemplate = name.hasSuffix("Template") || id == "com.electron.ollama"
                return image
            }
        }
        return nil
    }

    // ArtCraft bundles its 22-point, 2x status template in the main binary.
    // Map once per launch, without executing code or depending on file offsets.
    private static let artCraftIcon: NSImage? = {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "ai.storyteller.artcraft-launcher"),
              let executable = Bundle(url: url)?.executableURL,
              let data = try? Data(contentsOf: executable, options: .alwaysMapped) else { return nil }
        return artCraftTemplate(in: data)
    }()

    static func artCraftTemplate(in data: Data) -> NSImage? {
        // PNG signature and IHDR for a 44 x 44, 8-bit RGBA image.
        let header = Data([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
                           0, 0, 0, 44, 0, 0, 0, 44, 8, 6])
        let end = Data([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])
        guard let start = data.range(of: header) else { return nil }
        let limit = min(data.endIndex, start.upperBound + 16_384)
        guard let tail = data.range(of: end, in: start.upperBound..<limit),
              let image = NSImage(data: data.subdata(in: start.lowerBound..<tail.upperBound)),
              image.isValid else { return nil }
        image.isTemplate = true
        return image
    }
}
