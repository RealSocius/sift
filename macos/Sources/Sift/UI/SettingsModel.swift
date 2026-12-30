import AppKit
import Observation
import ServiceManagement
import SiftBridge
import UniformTypeIdentifiers

@Observable
final class SettingsModel {
    private(set) var isCommandSpaceTaken = false
    private(set) var launchesAtLogin = false
    private(set) var hasFullDiskAccess = false
    private(set) var canPaste = false
    private(set) var ignoredApps: [IgnoredApp] = []

    let searchShortcut: ShortcutRecorder
    let clipboardShortcut: ShortcutRecorder
    let usageClearing: HistoryClearing
    let clipboardClearing: HistoryClearing
    let updater = Updater()
    let quickAI = QuickAISettingsModel()
    let indexer: FileIndexer
    let clipboard: ClipboardRecorder
    let plugins: PluginLibrary
    let pluginInstaller: PluginInstaller
    let menuBarSettingChanged: () -> Void

    init(
        engine: SiftEngine, indexer: FileIndexer, clipboard: ClipboardRecorder, plugins: PluginLibrary,
        register: @escaping (ShortcutAction, Shortcut?) -> Bool, onMenuBarChanged: @escaping () -> Void
    ) {
        self.indexer = indexer
        self.clipboard = clipboard
        self.plugins = plugins
        pluginInstaller = PluginInstaller(library: plugins)
        menuBarSettingChanged = onMenuBarChanged
        searchShortcut = ShortcutRecorder(action: .search) { register(.search, $0) }
        clipboardShortcut = ShortcutRecorder(action: .clipboard) { register(.clipboard, $0) }
        usageClearing = HistoryClearing { try engine.clearHistory() }
        clipboardClearing = HistoryClearing { try clipboard.clear() }
    }

    /// Reads what can change outside Sift, in System Settings.
    func refresh() {
        launchesAtLogin = LaunchAtLogin.isEnabled
        hasFullDiskAccess = FullDiskAccess.isGranted
        canPaste = Paster.isAllowed
        ignoredApps = IgnoredApp.installed()
        isCommandSpaceTaken = Shortcut.commandSpace.isUsedBySystem
        searchShortcut.refresh()
        clipboardShortcut.refresh()
        clipboard.refresh()
        plugins.reload()
        quickAI.refresh()
    }

    func openPluginFolder() {
        do {
            try PluginLibrary.createFolder()
        } catch {
            logger.error("Could not create the plugin folder: \(error.localizedDescription)")
            return
        }
        NSWorkspace.shared.open(PluginLibrary.folder)
    }

    func toggleRecording(_ shortcut: ShortcutRecorder) {
        let wasRecording = shortcut.isRecording
        cancelRecording()
        if !wasRecording { shortcut.start() }
    }

    func cancelRecording() {
        searchShortcut.cancel()
        clipboardShortcut.cancel()
    }

    func clipboardSettingChanged() {
        cancelRecording()
        clipboard.refresh()
        if ClipboardSetting.isOn {
            clipboardShortcut.turnOn()
            clipboardClearing.reset()
        } else {
            clipboardShortcut.turnOff()
            // Otherwise what is stored would stay without the user noticing.
            if clipboard.hasEntries { clipboardClearing.ask() }
        }
    }

    func chooseIgnoredApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Ignore"
        guard panel.runModal() == .OK else { return }
        panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.forEach(IgnoredApps.add)
        ignoredApps = IgnoredApp.installed()
    }

    func stopIgnoring(_ app: IgnoredApp) {
        IgnoredApps.remove(app.id)
        ignoredApps = IgnoredApp.installed()
    }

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

    func windowClosed() {
        cancelRecording()
        usageClearing.reset()
        clipboardClearing.reset()
        quickAI.windowClosed()
        pluginInstaller.windowClosed()
    }
}
