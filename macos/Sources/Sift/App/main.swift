import AppKit
import SiftBridge

#if DEV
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
    engine.setCommands(commands: BuiltInCommand.all)
    engine.setOffersWebSearch(offers: WebSearch.isAvailable)
    var index: FileIndex?
    if FileSearchSetting.isOn, FileSource.saved == .sift {
        let duration = clock.measure { index = FileIndexer.makeIndex() }
        print("Indexed \(index!.count()) files and folders in \(duration)")
    }
    var files: [Item] = []
    let spotlight = clock.measure { files = FileSearchSetting.isOn && index == nil ? FileSearch.searchNow(query) : [] }
    var results: [SearchResult] = []
    let limit = UInt32(SearchModel.maxResults)
    let search = clock.measure {
        results = if let path = TypedPath.expand(query) {
            listPath(path: path, limit: limit)
        } else {
            engine.search(
                query: query, files: index.map { engine.fileCandidates(query: query, index: $0) } ?? files, limit: limit
            )
        }
    }
    for result in results {
        switch result {
        case .calculation(let value): print("= \(value)")
        case .app(let name, let path): print("app\t\(name)\t\(path)")
        case .command(let name, let id): print("command\t\(name)\t\(id)")
        case .setting(let name, let path): print("setting\t\(name)\t\(path)")
        case .folder(let name, let path, _): print("folder\t\(name)\t\(path)")
        case .file(let name, let path, _): print("file\t\(name)\t\(path)")
        case .webSearch: print("web\t\(WebSearch.url(for: query)?.absoluteString ?? "")")
        }
    }
    print("\(apps.count) apps in \(discovery), \(pages.count) settings in \(settings), \(files.count) files in \(spotlight), ranking \(search)")
    exit(0)
}

// `Sift --ask <question>` prints the answer and timings, with a second between
// getting ready and asking, as if someone were typing.
if let flag = CommandLine.arguments.firstIndex(of: "--ask") {
    let question = CommandLine.arguments.dropFirst(flag + 1).joined(separator: " ")
    let conversation = Conversations.make(provider: .saved, model: .saved)
    conversation.prepare()
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        let started = ContinuousClock.now
        var first: Duration?
        conversation.ask(question) { event in
            switch event {
            case .text(let text):
                first = first ?? ContinuousClock.now - started
                print(text, terminator: "")
            case .finished:
                print("\nFirst words after \(first.map(String.init(describing:)) ?? "-"), all after \(ContinuousClock.now - started)")
                exit(0)
            case .failed(let error):
                print("Failed: \(error)")
                exit(1)
            }
        }
    }
    RunLoop.main.run()
}
#endif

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
