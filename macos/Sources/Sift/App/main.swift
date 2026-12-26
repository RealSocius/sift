import AppKit
import SiftBridge

// `Sift --query <text>` prints results and timings without opening the UI.
if let flag = CommandLine.arguments.firstIndex(of: "--query") {
    let query = CommandLine.arguments.dropFirst(flag + 1).joined(separator: " ")
    let clock = ContinuousClock()
    let engine = SiftEngine()
    var apps: [AppEntry] = []
    let discovery = clock.measure { apps = AppDiscovery.installedApps() }
    engine.setApps(apps: apps)
    var results: [SearchResult] = []
    let search = clock.measure { results = engine.search(query: query, limit: 8) }
    for result in results {
        switch result {
        case .calculation(let value): print("= \(value)")
        case .app(let name, let path): print("\(name)\t\(path)")
        }
    }
    print("\(apps.count) apps, discovery \(discovery), search \(search)")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
