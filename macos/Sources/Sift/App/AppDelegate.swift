import AppKit
import Carbon.HIToolbox
import SiftBridge
import os

let logger = Logger(subsystem: "dev.sift.Sift", category: "app")

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine = UsageHistory.makeEngine()
    private lazy var panel = SearchPanel(model: SearchModel(engine: engine))
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        statusItem = makeStatusItem()
        hotKey = HotKey(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey)) { [weak self] in
            self?.panel.toggle()
        }
        if hotKey == nil {
            logger.error("Could not register Option-Space; use the menu bar icon")
        }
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
        show.keyEquivalentModifierMask = .option
        show.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Sift", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        return item
    }
}
