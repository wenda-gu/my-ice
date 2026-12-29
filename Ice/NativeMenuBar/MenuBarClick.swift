import AppKit
import ApplicationServices

/// One secondary click on a verified MenuBarAgent button. Only retain the
/// pointer's original position until the gesture finishes.
@MainActor
enum MenuBarClick {
    private static let hostID = "com.apple.MenuBarAgent"

    static var permitted: Bool {
        guard CGPreflightPostEventAccess() else { return false }
        guard #available(macOS 27.3, *) else { return AXIsProcessTrusted() }
        let options = [kAXTrustedCheckOptionTargetBundleIdentifier as String: kAXTrustedCheckTargetAllApplications]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func requestAccess() {
        let alert = NSAlert()
        var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = kAXTrustedCheckTargetAllApplications
            alert.messageText = "Request full System & App Protection Override?"
            alert.informativeText = "This allows My Ice to control all apps and monitor input across your Mac. My Ice uses it to find and right-click hidden menu bar buttons at startup. You can keep using per-app access instead."
        } else {
            alert.messageText = "Allow My Ice to control all apps?"
            alert.informativeText = "This version of macOS requires system-wide access to read and open app menus. It lets My Ice control all apps and monitor input. After approving access in System Settings, reopen My Ice to connect hidden menus."
        }
        alert.addButton(withTitle: "Request Full Access")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func validFrame(_ frame: CGRect, display: CGRect) -> Bool {
        frame.width >= 8 && frame.width <= 300 && frame.height >= 8 && frame.height <= 64 &&
            frame.minY >= display.minY && frame.maxY <= display.minY + 64 && display.contains(frame)
    }

    static func matches(owner: pid_t, target: pid_t, role: String) -> Bool {
        owner > 0 && owner == target && role == kAXButtonRole
    }

    private static func noButtonsOrModifiers() -> Bool {
        let modifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        return NSEvent.pressedMouseButtons == 0 && NSEvent.modifierFlags.intersection(modifiers).isEmpty
    }

    static func idle() -> Bool {
        noButtonsOrModifiers() && [CGEventType.mouseMoved, .keyDown, .leftMouseUp, .rightMouseUp, .scrollWheel].allSatisfy {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) > 0.35
        }
    }

    @MainActor
    struct Target {
        let element: AXUIElement
        let frame: CGRect
        let host: NSRunningApplication
        let app: NSRunningApplication

        // Depending on timing, hit testing returns the remote button, the
        // app's menu extra or the host's full-width menu bar window.
        private func verified(at point: CGPoint) -> Bool {
            guard !Task.isCancelled, !app.isTerminated, !host.isTerminated,
                  let current = locate(app), current.frame == frame, CFEqual(current.element, element)
            else { return false }
            var result: AXUIElement?
            var pid: pid_t = 0
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &result) == .success,
                  let hit = result, AXUIElementGetPid(hit, &pid) == .success else { return false }
            if CFEqual(hit, element) { return true }
            if pid == app.processIdentifier {
                return NativeAppMenu.attribute(hit, kAXRoleAttribute) as? String == kAXMenuBarItemRole &&
                    NativeAppMenu.attribute(hit, kAXSubroleAttribute) as? String == "AXMenuExtra" &&
                    bounds(of: hit) == frame
            }
            guard pid == host.processIdentifier,
                  NativeAppMenu.attribute(hit, kAXRoleAttribute) as? String == kAXWindowRole,
                  let rect = bounds(of: hit) else { return false }
            let display = CGDisplayBounds(CGMainDisplayID())
            return rect.contains(point) && rect.origin == display.origin &&
                rect.height <= 64 && rect.width == display.width
        }

        func rightClick(beforePress: () -> Void = {}) async -> Bool {
            let point = CGPoint(x: frame.midX, y: frame.midY)
            guard verified(at: point), idle(), let original = CGEvent(source: nil)?.location,
                  let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left),
                  let down = CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown, mouseCursorPosition: point, mouseButton: .right),
                  let up = CGEvent(mouseEventSource: nil, mouseType: .rightMouseUp, mouseCursorPosition: point, mouseButton: .right)
            else { return false }

            // MenuBarAgent needs the pointer over the button before mouse-down.
            func stillHere() -> Bool {
                guard let now = CGEvent(source: nil)?.location else { return false }
                return hypot(now.x - point.x, now.y - point.y) < 2
            }
            move.post(tap: .cghidEventTap)
            defer {
                if stillHere(), NSEvent.pressedMouseButtons == 0 {
                    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: original,
                            mouseButton: .left)?.post(tap: .cghidEventTap)
                }
            }
            try? await Task.sleep(for: .milliseconds(130))
            guard verified(at: point), noButtonsOrModifiers(), stillHere(),
                  CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 0.35
            else { return false }
            for event in [down, up] {
                event.flags = []
                event.setIntegerValueField(.mouseEventClickState, value: 1)
                event.setIntegerValueField(.mouseEventButtonNumber, value: 1)
            }
            beforePress()
            down.post(tap: .cghidEventTap)
            // Always pair the down with an up, including during cancellation.
            try? await Task.sleep(for: .milliseconds(70))
            up.post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(120))
            return true
        }
    }

    private static func bounds(of element: AXUIElement) -> CGRect? {
        guard let value = NativeAppMenu.attribute(element, "AXFrame"),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        return AXValueGetValue(value as! AXValue, .cgRect, &rect) ? rect : nil
    }

    // The system hit test returns the whole MenuBarAgent window on macOS
    // 27.3. Its status buttons are remote AX elements owned by the actual apps.
    // Require one target button in that window and no overlapping buttons.
    static func locate(_ app: NSRunningApplication) -> Target? {
        guard permitted, !app.isTerminated,
              let host = NSRunningApplication.runningApplications(withBundleIdentifier: hostID).first,
              host.bundleURL?.path == "/System/Library/CoreServices/MenuBarAgent.app" else { return nil }
        let root = AXUIElementCreateApplication(host.processIdentifier)
        let display = CGDisplayBounds(CGMainDisplayID())
        var candidates: [Target] = []
        var others: [CGRect] = []
        for window in NativeAppMenu.children(root) where NativeAppMenu.attribute(window, kAXRoleAttribute) as? String == kAXWindowRole {
            for group in NativeAppMenu.children(window) where NativeAppMenu.attribute(group, kAXRoleAttribute) as? String == kAXGroupRole {
                for button in NativeAppMenu.children(group) {
                    var pid: pid_t = 0
                    guard AXUIElementGetPid(button, &pid) == .success,
                          let role = NativeAppMenu.attribute(button, kAXRoleAttribute) as? String,
                          role == kAXButtonRole, let rect = bounds(of: button),
                          validFrame(rect, display: display) else { continue }
                    if matches(owner: pid, target: app.processIdentifier, role: role) {
                        candidates.append(Target(element: button, frame: rect, host: host, app: app))
                    } else {
                        others.append(rect)
                    }
                }
            }
        }
        guard candidates.count == 1, let candidate = candidates.first,
              !others.contains(where: { $0.contains(CGPoint(x: candidate.frame.midX, y: candidate.frame.midY)) }) else { return nil }
        return candidate
    }
}
