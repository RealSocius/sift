import AppKit
import SiftBridge
import os

let logger = Logger(subsystem: "dev.sift.Sift", category: "app")

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine = UsageHistory.makeEngine()
    private let indexer = FileIndexer()
    private lazy var panel = SearchPanel(model: SearchModel(engine: engine, indexer: indexer))
    private lazy var settings = SettingsWindow(
        model: SettingsModel(engine: engine, indexer: indexer) { [weak self] in self?.register($0) ?? false }
    )
    /// Serial, so an older scan never replaces a newer one.
    private let scanQueue = DispatchQueue(label: "dev.sift.Sift.apps", qos: .userInitiated)
    private var appWatcher: FolderWatcher?
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var showItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        statusItem = makeStatusItem()
        _ = register(Shortcut.saved)
        logger.info("Full Disk Access: \(FullDiskAccess.isGranted)")
        let scan = { [engine] in
            let apps = AppDiscovery.installedApps()
            engine.setApps(apps: apps)
            logger.info("Indexed \(apps.count) apps")
        }
        // Watches before the first scan, so no change falls in between.
        appWatcher = FolderWatcher(folders: AppDiscovery.folders, queue: scanQueue) { _, _ in scan() }
        // Until the first scan finishes apps are missing from the results.
        scanQueue.async(execute: scan)
        indexer.refresh()
        // These only change with macOS itself.
        scanQueue.async { [engine] in engine.setSettings(pages: SettingsPages.all()) }
    }

    /// Opening Sift again while it runs shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel.show()
        return false
    }

    @objc private func showPanel() {
        panel.show()
    }

    @objc private func showSettings() {
        settings.show()
    }

    /// Replaces the registered shortcut. Returns false if macOS refuses.
    private func register(_ shortcut: Shortcut?) -> Bool {
        hotKey = nil  // First, because the same keys can't be registered twice.
        guard let shortcut else { return true }
        hotKey = HotKey(keyCode: UInt32(shortcut.keyCode), modifiers: shortcut.carbonModifiers) { [weak self] in
            self?.panel.toggle()
        }
        guard hotKey != nil else {
            logger.error("Could not register the shortcut; use the menu bar icon")
            return false
        }
        logger.info("Shortcut: \(shortcut.label, privacy: .public)")
        showItem?.keyEquivalent = shortcut.menuKey
        showItem?.keyEquivalentModifierMask = shortcut.modifiers
        return true
    }

    /// Never visible, but shortcuts such as ⌘V and ⌘W only work through a menu.
    private func makeMainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let appItem = NSMenuItem()  // The first item is always the app menu.
        appItem.submenu = app
        main.addItem(appItem)
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Sift")
        let menu = NSMenu()
        let show = menu.addItem(withTitle: "Show Sift", action: #selector(showPanel), keyEquivalent: "")
        show.target = self
        showItem = show
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Sift", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        return item
    }
}
