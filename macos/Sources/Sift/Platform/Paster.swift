import AppKit
import Carbon.HIToolbox

/// Presses ⌘V in the active app, which needs Accessibility permission.
enum Paster {
    /// Until macOS has moved the keyboard from Sift's panel back to the app.
    private static let focusDelay: DispatchTimeInterval = .milliseconds(80)

    static var isAllowed: Bool {
        AXIsProcessTrusted()
    }

    /// Asking adds Sift to the list in System Settings. macOS shows its own
    /// dialog only the first time, so this opens the list as well.
    static func requestAccess() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        NSWorkspace.shared.open(URL(string: pane)!)
    }

    static func paste() {
        DispatchQueue.main.asyncAfter(deadline: .now() + focusDelay) {
            for isDown in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: isDown)
                event?.flags = .maskCommand
                event?.post(tap: .cghidEventTap)
            }
        }
    }
}
