import AppKit
import Observation
import SiftBridge

@Observable
final class SearchModel {
    static let maxResults = 8

    var query = "" {
        didSet { if query != oldValue { search() } }
    }
    private(set) var results: [SearchResult] = []
    var selection = 0

    @ObservationIgnored var onResultsChanged: () -> Void = {}
    @ObservationIgnored private let engine: SiftEngine

    init(engine: SiftEngine) {
        self.engine = engine
    }

    func reset() {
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
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
        case .app(let name, let path):
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: path), configuration: .init()
            ) { _, error in
                if let error {
                    logger.error("Could not open \(name): \(error.localizedDescription)")
                }
            }
        }
        return true
    }

    // Runs on the main thread: a few hundred apps take well under a
    // millisecond. File search will need to be asynchronous.
    private func search() {
        let started = ContinuousClock.now
        results = engine.search(query: query, limit: UInt32(Self.maxResults))
        selection = 0
        logger.debug("Search took \(String(describing: ContinuousClock.now - started))")
        onResultsChanged()
    }
}
