import CoreServices
import Foundation
import SiftBridge
import os

/// Finds files by name in the background, in Sift's own index and through
/// Spotlight.
final class FileSearch {
    private static let minimumLength = 2
    /// Generous, because most matches can be filtered out as clutter.
    private static let maxMatches = 2000

    /// Skips Spotlight searches for text that is still being typed.
    private static let typingPause: DispatchTimeInterval = .milliseconds(50)

    private let engine: SiftEngine
    private let indexer: FileIndexer
    /// Concurrent, so a search never waits for an outdated, slower one.
    private let queue = DispatchQueue(label: "dev.sift.Sift.files", qos: .userInitiated, attributes: .concurrent)
    private let latest = OSAllocatedUnfairLock(initialState: 0)

    init(engine: SiftEngine, indexer: FileIndexer) {
        self.engine = engine
        self.indexer = indexer
    }

    /// Calls `onResults` on the main thread, each time with everything found so
    /// far and whether that is all. A newer search or `cancel` silences it.
    /// Returns false if `text` is too short to search for.
    func search(_ text: String, onResults: @escaping ([Item], Bool) -> Void) -> Bool {
        let id = cancel()
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.count >= Self.minimumLength else { return false }
        let report = { [self] (items: [Item], isComplete: Bool) in
            DispatchQueue.main.async {
                if self.isLatest(id) { onResults(items, isComplete) }
            }
        }
        guard let index = indexer.index else {
            searchSpotlight(text, id: id, report: report)
            return true
        }
        let unreadable = indexer.unreadable.map { $0 + "/" }
        queue.async { [self] in
            guard isLatest(id) else { return }
            let indexed = engine.fileCandidates(query: text, index: index)
            report(indexed, unreadable.isEmpty)
            guard !unreadable.isEmpty else { return }
            // Spotlight only covers what the index couldn't read.
            searchSpotlight(text, id: id) { files, isComplete in
                report(indexed + files.filter { file in unreadable.contains { file.path.hasPrefix($0) } }, isComplete)
            }
        }
        return true
    }

    /// First reports names that start with `text`, then also those that contain it.
    private func searchSpotlight(_ text: String, id: Int, report: @escaping ([Item], Bool) -> Void) {
        queue.asyncAfter(deadline: .now() + Self.typingPause) { [self] in
            var found: [Item] = []
            let conditions = Self.conditions(for: text)
            for (index, condition) in conditions.enumerated() {
                guard isLatest(id) else { return }
                // Frees Spotlight's results right away, not whenever the thread ends.
                found += autoreleasepool { Self.files(matching: condition) { self.isLatest(id) } }
                report(Self.unique(found), index == conditions.count - 1)
            }
        }
    }

    @discardableResult
    func cancel() -> Int {
        latest.withLock { $0 += 1; return $0 }
    }

    /// The same search with only Spotlight, blocking until it is complete.
    static func searchNow(_ text: String) -> [Item] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.count >= minimumLength else { return [] }
        return unique(conditions(for: text).flatMap { files(matching: $0) })
    }

    private func isLatest(_ id: Int) -> Bool {
        latest.withLock { $0 == id }
    }

    /// Prefix first: it is several times faster and gives the best matches.
    private static func conditions(for text: String) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace)
        return [condition("\(escaped(text))*"), words.map { condition("*\(escaped($0))*") }.joined(separator: " && ")]
    }

    /// "cd" ignores case and accents.
    private static func condition(_ pattern: String) -> String {
        "kMDItemFSName == \"\(pattern)\"cd"
    }

    private static func escaped(_ text: some StringProtocol) -> String {
        var escaped = ""
        for character in text {
            if "\\\"*?".contains(character) { escaped.append("\\") }
            escaped.append(character)
        }
        return escaped
    }

    private static func unique(_ items: [Item]) -> [Item] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.path).inserted }
    }

    /// Gives up once `isWanted` turns false.
    private static func files(matching condition: String, isWanted: () -> Bool = { true }) -> [Item] {
        // Fetching the type with the results is much faster than asking each
        // item. Spotlight doesn't offer paths this way.
        let attributes = [kMDItemContentType] as CFArray
        guard let query = MDQueryCreate(kCFAllocatorDefault, condition as CFString, attributes, nil) else {
            logger.error("Spotlight rejected a file query")
            return []
        }
        MDQuerySetSearchScope(query, [kMDQueryScopeHome] as CFArray, 0)
        MDQuerySetMaxCount(query, maxMatches)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else {
            logger.error("Spotlight could not run a file query")
            return []
        }
        guard isWanted() else { return [] }
        var filter = ClutterFilter()
        return (0..<MDQueryGetResultCount(query)).compactMap { index in
            guard let pointer = MDQueryGetResultAtIndex(query, index) else { return nil }
            let item = Unmanaged<MDItem>.fromOpaque(pointer).takeUnretainedValue()
            guard var path = MDItemCopyAttribute(item, kMDItemPath) as? String else { return nil }
            path.makeContiguousUTF8()  // Reading Spotlight's own strings is slow.
            guard !filter.isClutter(path) else { return nil }
            // Documents that are really folders, such as .numbers, have their own type.
            let isFolder = value(of: kMDItemContentType, at: index, in: query) == "public.folder"
            return Item(
                name: (path as NSString).lastPathComponent, path: path, isFolder: isFolder,
                checkout: findCheckout(path: path)
            )
        }
    }

    private static func value(of attribute: CFString, at index: Int, in query: MDQuery) -> String? {
        guard let pointer = MDQueryGetAttributeValueOfResultAtIndex(query, attribute, index) else { return nil }
        return Unmanaged<CFTypeRef>.fromOpaque(pointer).takeUnretainedValue() as? String
    }
}
