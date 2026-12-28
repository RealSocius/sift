import AppKit
import Observation
import SiftBridge

@Observable
final class SearchModel {
    static let maxResults = 9

    var query = "" {
        didSet { if query != oldValue { queryChanged() } }
    }
    private(set) var results: [SearchResult] = []
    /// Group titles by the index of the result they stand above. Empty if
    /// there is only one group, which needs none.
    private(set) var headers: [Int: String] = [:]
    var selection = 0

    @ObservationIgnored var onResultsChanged: () -> Void = {}
    @ObservationIgnored private let engine: SiftEngine
    @ObservationIgnored private let indexer: FileIndexer
    @ObservationIgnored private let fileSearch = FileSearch()
    @ObservationIgnored private var files: [Item] = []
    /// Concurrent, so a slow disk only holds up its own folders.
    @ObservationIgnored private let pathQueue = DispatchQueue(
        label: "dev.sift.Sift.paths", qos: .userInitiated, attributes: .concurrent
    )

    init(engine: SiftEngine, indexer: FileIndexer) {
        self.engine = engine
        self.indexer = indexer
    }

    func reset() {
        fileSearch.cancel()
        files = []
        query = ""
    }

    func moveSelection(by offset: Int) {
        guard !results.isEmpty else { return }
        selection = (selection + offset + results.count) % results.count
    }

    /// Runs the selected result. Returns false if there is none.
    func activateSelection() -> Bool {
        guard results.indices.contains(selection) else { return false }
        switch results[selection] {
        case .calculation(let value):
            copy(value)
        case .app(_, let path), .folder(_, let path), .file(_, let path):
            open(path)
        case .setting(_, let path):
            if SettingsPages.open(path) { recordUse(path, query: query) }
        }
        return true
    }

    /// Selects the item in a Finder window. Returns false if the selected
    /// result isn't one Finder can show.
    func revealSelection() -> Bool {
        guard results.indices.contains(selection), let path = results[selection].pathInFinder else { return false }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        recordUse(path, query: query)
        return true
    }

    /// Returns false if the selected result has no path.
    func copySelectionPath() -> Bool {
        guard results.indices.contains(selection), let path = results[selection].pathInFinder else { return false }
        copy(path)
        recordUse(path, query: query)
        return true
    }

    /// Fills in the selected name while a path is being typed. Returns false
    /// if there is nothing to fill in.
    func completeSelection() -> Bool {
        guard TypedPath.expand(query) != nil, results.indices.contains(selection) else { return false }
        switch results[selection] {
        case .folder(_, let path): query = TypedPath.complete(query, with: path, isFolder: true)
        case .file(_, let path): query = TypedPath.complete(query, with: path, isFolder: false)
        case .calculation, .app, .setting: return false
        }
        return true
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func open(_ path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path), configuration: .init()) { [weak self, query] _, error in
            if let error {
                logger.error("Could not open an item: \(error.localizedDescription)")
                return
            }
            self?.recordUse(path, query: query)
        }
    }

    private func recordUse(_ path: String, query: String) {
        do {
            try engine.recordUse(path: path, query: query)
        } catch {
            logger.error("Could not save usage: \(error.localizedDescription)")
        }
    }

    private func queryChanged() {
        if let path = TypedPath.expand(query) {
            fileSearch.cancel()
            files = []
            list(path)
            return
        }
        // Files from the previous query stay as candidates until new ones
        // arrive, so the list doesn't flicker while typing.
        updateResults()
        selection = 0
        guard FileSearchSetting.isOn else { return }
        let hasIndex = indexer.index != nil
        let unreadable = indexer.unreadable.map { $0 + "/" }
        if hasIndex, unreadable.isEmpty {
            fileSearch.cancel()
            files = []
            return
        }
        fileSearch.search(query) { [weak self] files in
            // Beside Sift's index, Spotlight only covers what that couldn't read.
            self?.show(hasIndex ? files.filter { file in unreadable.contains { file.path.hasPrefix($0) } } : files)
        }
    }

    private func show(_ newFiles: [Item]) {
        files = newFiles
        keepSelection { updateResults() }
    }

    private func list(_ path: String) {
        // Until the disk answers, only keep what still matches, so that Return
        // never opens something else.
        setResults(results.filter { result in
            guard let shown = result.pathInFinder,
                  let typed = shown.range(of: path, options: [.anchored, .caseInsensitive, .diacriticInsensitive])
            else { return false }
            return !shown[typed.upperBound...].contains("/")
        })
        selection = 0
        pathQueue.async { [weak self, query] in
            let found = listPath(path: path, limit: UInt32(Self.maxResults))
            DispatchQueue.main.async {
                guard let self, self.query == query else { return }
                self.keepSelection { self.setResults(found) }
            }
        }
    }

    /// Keeps a selection the user has moved on the same item.
    private func keepSelection(during update: () -> Void) {
        let selected = selection > 0 && results.indices.contains(selection) ? results[selection] : nil
        update()
        selection = selected.flatMap { results.firstIndex(of: $0) } ?? 0
    }

    private func setResults(_ newResults: [SearchResult]) {
        results = newResults
        headers = Self.headers(for: results)
        onResultsChanged()
    }

    private static func headers(for results: [SearchResult]) -> [Int: String] {
        let titles = results.map(\.groupTitle)
        guard Set(titles).count > 1 else { return [:] }
        var headers: [Int: String] = [:]
        for (index, title) in titles.enumerated() where index == 0 || titles[index - 1] != title {
            headers[index] = title
        }
        return headers
    }

    // Runs on the main thread: ranking what is already in memory is fast.
    private func updateResults() {
        let started = ContinuousClock.now
        let limit = UInt32(Self.maxResults)
        let ranked = if FileSearchSetting.isOn, let index = indexer.index {
            engine.searchIndex(query: query, index: index, files: files, limit: limit)
        } else {
            engine.search(query: query, files: files, limit: limit)
        }
        logger.debug("Ranking took \(String(describing: ContinuousClock.now - started))")
        setResults(ranked)
    }
}

extension SearchResult {
    /// Nil for what isn't a file, folder, or app.
    var pathInFinder: String? {
        switch self {
        case .app(_, let path), .folder(_, let path), .file(_, let path): path
        case .calculation, .setting: nil
        }
    }
}

private extension SearchResult {
    /// Nil for a calculation, which speaks for itself.
    var groupTitle: String? {
        switch self {
        case .calculation: nil
        case .app: "Apps"
        case .setting: "Settings"
        case .folder: "Folders"
        case .file: "Files"
        }
    }
}
