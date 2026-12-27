import AppKit
import Carbon.HIToolbox
import Observation
import ServiceManagement
import SiftBridge

@Observable
final class SettingsModel {
    private(set) var shortcut = Shortcut.saved
    private(set) var isRecording = false
    private(set) var shortcutError: String?
    /// macOS has the current shortcut too, so Sift may not open.
    private(set) var isShortcutTaken = false
    private(set) var isCommandSpaceTaken = false
    private(set) var launchesAtLogin = false
    private(set) var hasFullDiskAccess = false
    // Here because @State needs a macro the Command Line Tools don't include.
    var isConfirmingClear = false
    private(set) var isHistoryCleared = false
    private(set) var historyError: String?

    let updater = Updater()
    let indexer: FileIndexer

    /// Registers a shortcut, or none for nil. Returns false if macOS refuses.
    @ObservationIgnored private let register: (Shortcut?) -> Bool
    @ObservationIgnored private let engine: SiftEngine
    @ObservationIgnored private var keyMonitor: Any?

    init(engine: SiftEngine, indexer: FileIndexer, register: @escaping (Shortcut?) -> Bool) {
        self.engine = engine
        self.indexer = indexer
        self.register = register
    }

    /// Reads what can change outside Sift, in System Settings.
    func refresh() {
        launchesAtLogin = LaunchAtLogin.isEnabled
        hasFullDiskAccess = FullDiskAccess.isGranted
        isShortcutTaken = shortcut.isUsedBySystem
        isCommandSpaceTaken = Shortcut.commandSpace.isUsedBySystem
    }

    // MARK: Shortcut

    func startRecording() {
        guard !isRecording else { return }
        isRecording = true
        shortcutError = nil
        // Otherwise pressing the current shortcut would open the panel.
        _ = register(nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.record(event)
            return nil
        }
    }

    func cancelRecording() {
        guard isRecording else { return }
        stopMonitoring()
        restoreShortcut()
    }

    func use(_ new: Shortcut) {
        stopMonitoring()
        if register(new) {
            shortcut = new
            new.save()
            shortcutError = nil
        } else {
            restoreShortcut()
            shortcutError = "\(new.label) isn’t available. Another app may be using it."
        }
        refresh()
    }

    private func record(_ event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape {
            cancelRecording()
        } else if let new = Shortcut(event: event) {
            use(new)
        } else {
            shortcutError = "Include ⌘, ⌥, or ⌃."
        }
    }

    private func stopMonitoring() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        isRecording = false
    }

    private func restoreShortcut() {
        shortcutError = register(shortcut) ? nil : "\(shortcut.label) isn’t available. Choose another shortcut."
    }

    // MARK: Everything else

    func setLaunchesAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
        } catch {
            logger.error("Could not change launch at login: \(error.localizedDescription, privacy: .public)")
            // macOS refuses if the user turned Sift off there; only they can undo it.
            SMAppService.openSystemSettingsLoginItems()
        }
        refresh()
    }

    func clearHistory() {
        do {
            try engine.clearHistory()
            isHistoryCleared = true
            historyError = nil
        } catch {
            logger.error("Could not clear usage: \(error.localizedDescription, privacy: .public)")
            historyError = "Couldn’t clear the history."
        }
    }

    func windowClosed() {
        cancelRecording()
        isHistoryCleared = false
        historyError = nil
    }
}
