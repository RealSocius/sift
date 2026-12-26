import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SiftBridge
import os

let logger = Logger(subsystem: "dev.sift.Sift", category: "app")

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let engine = UsageHistory.makeEngine()
    private lazy var panel = SearchPanel(model: SearchModel(engine: engine))
    private let shortcut = ShortcutModifier.saved
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        statusItem = makeStatusItem()
        hotKey = HotKey(keyCode: UInt32(kVK_Space), modifiers: shortcut.carbon) { [weak self] in
            self?.panel.toggle()
        }
        if hotKey == nil {
            logger.error("Could not register the shortcut; use the menu bar icon")
        } else {
            logger.info("Shortcut: \(self.shortcut.rawValue, privacy: .public)-space")
        }
        logger.info("Full Disk Access: \(FullDiskAccess.isGranted)")
        // Until the first scan finishes apps are missing from the results.
        DispatchQueue.global(qos: .userInitiated).async { [engine] in
            let apps = AppDiscovery.installedApps()
            engine.setApps(apps: apps)
            logger.info("Indexed \(apps.count) apps")
        }
    }

    /// Opening Sift again while it runs shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel.show()
        return false
    }

    @objc private func showPanel() {
        panel.show()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            try LaunchAtLogin.set(!LaunchAtLogin.isEnabled)
        } catch {
            logger.error("Could not change launch at login: \(error.localizedDescription, privacy: .public)")
            // macOS refuses if the user turned Sift off there; only they can undo it.
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc private func openFullDiskAccess() {
        FullDiskAccess.openSettings()
    }

    /// Runs each time the menu opens, so the items follow System Settings.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleLaunchAtLogin) {
            item.state = LaunchAtLogin.isEnabled ? .on : .off
        }
        if item.action == #selector(openFullDiskAccess) {
            item.isHidden = FullDiskAccess.isGranted
        }
        return true
    }

    /// Never visible, but editing shortcuts such as ⌘V only work through a menu.
    private func makeMainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(NSMenuItem())  // The first item is always the app menu.
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Sift")
        let menu = NSMenu()
        let show = menu.addItem(withTitle: "Show Sift", action: #selector(showPanel), keyEquivalent: " ")
        show.keyEquivalentModifierMask = shortcut.cocoa
        show.target = self
        let login = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        let access = menu.addItem(withTitle: "Allow Searching All Files…", action: #selector(openFullDiskAccess), keyEquivalent: "")
        access.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Sift", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        return item
    }
}
