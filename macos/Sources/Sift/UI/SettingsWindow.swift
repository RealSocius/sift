import AppKit
import SwiftUI

final class SettingsWindow: NSWindow, NSWindowDelegate {
    private let model: SettingsModel

    init(model: SettingsModel) {
        self.model = model
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "Sift Settings"
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace]
        contentViewController = NSHostingController(rootView: SettingsView(model: model))
        delegate = self
    }

    func show() {
        model.refresh()
        if !isVisible { center() }
        // Sift has no Dock icon, so it is rarely the active app already.
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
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
