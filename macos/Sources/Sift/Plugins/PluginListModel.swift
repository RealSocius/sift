import Foundation
import Observation

/// A list from a plugin, with what the user typed and selected.
@Observable
final class PluginListModel {
    private(set) var list: PluginList
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            filter()
            selection = 0
        }
    }
    private(set) var items: [PluginList.Item] = []
    /// Section titles by the index of the item they stand above.
    private(set) var headers: [Int: String] = [:]
    var selection = 0

    init(_ list: PluginList) {
        self.list = list
        filter()
    }

    var selectedItem: PluginList.Item? {
        items.indices.contains(selection) ? items[selection] : nil
    }

    /// Keeps a selection the user has moved on the same item.
    func update(_ newList: PluginList) {
        let selected = selection > 0 ? selectedItem?.id : nil
        list = newList
        filter()
        selection = items.firstIndex { $0.id == selected } ?? 0
    }

    func moveSelection(by offset: Int) {
        guard !items.isEmpty else { return }
        selection = (selection + offset + items.count) % items.count
    }

    private func filter() {
        let words = query.split(whereSeparator: \.isWhitespace)
        let found = list.sections.flatMap { section in
            section.items
                .filter { item in words.allSatisfy { item.matches($0) } }
                .map { (title: section.title, item: $0) }
        }
        items = found.map(\.item)
        headers = found.map(\.title).groupStarts
    }
}

private extension PluginList.Item {
    /// Ignores case and accents.
    func matches(_ word: Substring) -> Bool {
        let shown = lines
            .flatMap { ($0.left ?? []) + ($0.right ?? []) }
            .flatMap { [$0.text, $0.tag].compactMap(\.self) }
        return (shown + (keywords ?? [])).contains { $0.localizedStandardContains(word) }
    }
}
