import AppKit
import Carbon.HIToolbox
import Observation

/// Lets the user change one of Sift's shortcuts.
@Observable
final class ShortcutRecorder {
    let action: ShortcutAction
    private(set) var shortcut: Shortcut
    private(set) var isRecording = false
    private(set) var errorMessage: String?
    /// macOS has the current shortcut too, so it may not reach Sift.
    private(set) var isTaken = false

    /// Registers a shortcut, or none for nil. Returns false if macOS refuses.
    @ObservationIgnored private let register: (Shortcut?) -> Bool
    @ObservationIgnored private var keyMonitor: Any?

    init(action: ShortcutAction, register: @escaping (Shortcut?) -> Bool) {
        self.action = action
        self.register = register
        shortcut = .saved(for: action)
    }

    /// Reads what can change outside Sift, in System Settings.
    func refresh() {
        isTaken = shortcut.isUsedBySystem
    }

    func start() {
        guard !isRecording else { return }
        isRecording = true
        errorMessage = nil
        // Otherwise pressing the current shortcut would open the panel.
        turnOff()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.record(event)
            return nil
        }
    }

    func cancel() {
        guard isRecording else { return }
        stopMonitoring()
        turnOn()
    }

    func use(_ new: Shortcut) {
        stopMonitoring()
        if register(new) {
            shortcut = new
            new.save(for: action)
            errorMessage = nil
        } else {
            turnOn()
            errorMessage = "\(new.label) isn’t available. Another app may be using it."
        }
        refresh()
    }

    func turnOn() {
        errorMessage = register(shortcut) ? nil : "\(shortcut.label) isn’t available. Choose another shortcut."
    }

    func turnOff() {
        _ = register(nil)
    }

    private func record(_ event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape {
            cancel()
        } else if let new = Shortcut(event: event) {
            use(new)
        } else {
            errorMessage = "Include ⌘, ⌥, or ⌃."
        }
    }

    private func stopMonitoring() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        isRecording = false
    }
}
