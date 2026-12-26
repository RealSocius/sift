import AppKit
import SiftBridge

// `Sift --query <text>` prints results and timings without opening the UI.
if let flag = CommandLine.arguments.firstIndex(of: "--query") {
    let query = CommandLine.arguments.dropFirst(flag + 1).joined(separator: " ")
    let clock = ContinuousClock()
    let engine = UsageHistory.makeEngine()
    var apps: [Item] = []
    let discovery = clock.measure { apps = AppDiscovery.installedApps() }
    engine.setApps(apps: apps)
    var pages: [SettingsPage] = []
    let settings = clock.measure { pages = SettingsPages.all() }
    engine.setSettings(pages: pages)
    var files: [Item] = []
    let spotlight = clock.measure { files = FileSearchSetting.isOn ? FileSearch.searchNow(query) : [] }
    var results: [SearchResult] = []
    let search = clock.measure { results = engine.search(query: query, files: files, limit: UInt32(SearchModel.maxResults)) }
    for result in results {
        switch result {
        case .calculation(let value): print("= \(value)")
        case .app(let name, let path): print("app\t\(name)\t\(path)")
        case .setting(let name, let path): print("setting\t\(name)\t\(path)")
        case .folder(let name, let path): print("folder\t\(name)\t\(path)")
        case .file(let name, let path): print("file\t\(name)\t\(path)")
        }
    }
    print("\(apps.count) apps in \(discovery), \(pages.count) settings in \(settings), \(files.count) files in \(spotlight), ranking \(search)")
    exit(0)
}

// `Sift --launch-at-login on|off` does the same as the setting.
if let flag = CommandLine.arguments.firstIndex(of: "--launch-at-login") {
    let value = CommandLine.arguments.dropFirst(flag + 1).first
    guard value == "on" || value == "off" else {
        print("Usage: Sift --launch-at-login on|off")
        exit(2)
    }
    do {
        try LaunchAtLogin.set(value == "on")
    } catch {
        print("Could not change launch at login: \(error.localizedDescription)")
        exit(1)
    }
    print("Launch at login is \(LaunchAtLogin.isEnabled ? "on" : "off")")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
