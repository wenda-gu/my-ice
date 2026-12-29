import AppKit

/// Stay visible while the user opens another app's menu. An NSAlert shown
/// outside a modal session or sheet can render as a blank window on macOS 27.
@MainActor
final class MenuHelpPanel: NSPanel {
    private let onCancel: () -> Void

    init(appName: String, onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
        super.init(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        title = "My Ice"
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false

        let heading = NSTextField(wrappingLabelWithString: "Right-click the \(appName) icon in the menu bar")
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        let instructions = NSTextField(wrappingLabelWithString:
            "Press Escape to close the menu. My Ice will hide the icon again.")
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelOperation(_:)))
        cancel.keyEquivalent = "\u{1b}"

        let content = NSView()
        for view in [heading, instructions, cancel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let textWidth: CGFloat = 300
        for label in [heading, instructions] {
            label.preferredMaxLayoutWidth = textWidth
            label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20).isActive = true
            label.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20).isActive = true
        }
        NSLayoutConstraint.activate([
            heading.widthAnchor.constraint(equalToConstant: textWidth),
            heading.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            instructions.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
            cancel.topAnchor.constraint(equalTo: instructions.bottomAnchor, constant: 18),
            cancel.trailingAnchor.constraint(equalTo: instructions.trailingAnchor),
            cancel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])
        setContentSize(content.fittingSize)
        contentView = content
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel()
    }
}
