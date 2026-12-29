import AppKit

final class SettingsWindow: NSWindow, NSWindowDelegate {
    private let model: SettingsModel

    init(model: SettingsModel) {
        self.model = model
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace]
        toolbarStyle = .preference
        contentViewController = SettingsTabs(model: model)
        setContentSize(SettingsTabs.size)
        title = "Sift Settings"
        delegate = self
    }

    func show() {
        model.refresh()
        if !isVisible { center() }
        // Sift has no Dock icon, so it is rarely the active app already.
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    /// Escape.
    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }

    /// The user may be coming back from System Settings.
    func windowDidBecomeKey(_ notification: Notification) {
        model.refresh()
    }

    func windowDidResignKey(_ notification: Notification) {
        model.cancelRecording()
    }

    func windowWillClose(_ notification: Notification) {
        model.windowClosed()
    }
}
