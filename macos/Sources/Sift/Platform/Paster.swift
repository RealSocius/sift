import ApplicationServices
import Carbon.HIToolbox

/// Presses ⌘V in the active app, which needs Accessibility permission.
enum Paster {
    /// Until macOS has moved the keyboard from Sift's panel back to the app.
    private static let focusDelay: DispatchTimeInterval = .milliseconds(80)

    static var isAllowed: Bool {
        AXIsProcessTrusted()
    }

    /// Shows macOS's own dialog, which leads to System Settings.
    static func requestAccess() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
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
