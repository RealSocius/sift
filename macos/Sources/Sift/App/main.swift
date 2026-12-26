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
    var files: [Item] = []
    let spotlight = clock.measure { files = FileSearch.searchNow(query) }
    var results: [SearchResult] = []
    let search = clock.measure { results = engine.search(query: query, files: files, limit: UInt32(SearchModel.maxResults)) }
    for result in results {
        switch result {
        case .calculation(let value): print("= \(value)")
        case .app(let name, let path), .file(let name, let path): print("\(name)\t\(path)")
        }
    }
    print("\(apps.count) apps in \(discovery), \(files.count) files in \(spotlight), ranking \(search)")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
