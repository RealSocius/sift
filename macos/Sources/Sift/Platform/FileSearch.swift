import CoreServices
import Foundation
import SiftBridge
import os

/// Finds files by name in the home folder through Spotlight's index.
final class FileSearch {
    private static let minimumLength = 2
    /// Generous, because most matches can be filtered out as clutter.
    private static let maxMatches = 2000

    /// Skips searches for text that is still being typed.
    private static let typingPause: DispatchTimeInterval = .milliseconds(50)

    /// Concurrent, so a search never waits for an outdated, slower one.
    private let queue = DispatchQueue(label: "dev.sift.Sift.files", qos: .userInitiated, attributes: .concurrent)
    private let latest = OSAllocatedUnfairLock(initialState: 0)

    /// Calls `onResults` on the main thread, first with names that start with
    /// `text`, then with names that contain it. A newer search or `cancel`
    /// silences it.
    func search(_ text: String, onResults: @escaping ([Item]) -> Void) {
        let id = cancel()
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.count >= Self.minimumLength else { return }

        queue.asyncAfter(deadline: .now() + Self.typingPause) { [self] in
            var found: [Item] = []
            for pattern in Self.patterns(for: text) {
                guard isLatest(id) else { return }
                found += Self.files(matching: pattern)
                let items = Self.unique(found)
                DispatchQueue.main.async {
                    if self.isLatest(id) { onResults(items) }
                }
            }
        }
    }

    @discardableResult
    func cancel() -> Int {
        latest.withLock { $0 += 1; return $0 }
    }

    /// The same search, blocking until it is complete.
    static func searchNow(_ text: String) -> [Item] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.count >= minimumLength else { return [] }
        return unique(patterns(for: text).flatMap(files(matching:)))
    }

    private func isLatest(_ id: Int) -> Bool {
        latest.withLock { $0 == id }
    }

    /// Prefix first: it is several times faster and gives the best matches.
    private static func patterns(for text: String) -> [String] {
        var escaped = ""
        for character in text {
            if "\\\"*?".contains(character) { escaped.append("\\") }
            escaped.append(character)
        }
        return ["\(escaped)*", "*\(escaped)*"]
    }

    private static func unique(_ items: [Item]) -> [Item] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.path).inserted }
    }

    private static func files(matching pattern: String) -> [Item] {
        // "cd" ignores case and accents.
        let condition = "kMDItemFSName == \"\(pattern)\"cd"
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
        return (0..<MDQueryGetResultCount(query)).compactMap { index in
            guard let pointer = MDQueryGetResultAtIndex(query, index) else { return nil }
            let item = Unmanaged<MDItem>.fromOpaque(pointer).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String, !isClutter(path) else {
                return nil
            }
            // Documents that are really folders, such as .numbers, have their own type.
            let isFolder = value(of: kMDItemContentType, at: index, in: query) == "public.folder"
            return Item(name: (path as NSString).lastPathComponent, path: path, isFolder: isFolder)
        }
    }

    private static func value(of attribute: CFString, at index: Int, in query: MDQuery) -> String? {
        guard let pointer = MDQueryGetAttributeValueOfResultAtIndex(query, attribute, index) else { return nil }
        return Unmanaged<CFTypeRef>.fromOpaque(pointer).takeUnretainedValue() as? String
    }

    private static let library = NSHomeDirectory() + "/Library/"
    private static let iCloudDrive = library + "Mobile Documents/"

    /// Files people don't look for by name: hidden ones, app data, installed
    /// packages, and apps with their contents (app search covers those).
    private static func isClutter(_ path: String) -> Bool {
        path.contains("/.")
            || path.contains("/node_modules/")
            || path.contains("/go/pkg/mod/")
            || path.hasSuffix(".app") || path.contains(".app/")
            || (path.hasPrefix(library) && !path.hasPrefix(iCloudDrive))
    }
}
