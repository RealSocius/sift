import AppKit
import Observation
import SiftBridge

@Observable
final class ClipboardModel {
    /// More than anyone scrolls through; searching finds the rest.
    private static let maxEntries: UInt32 = 200

    var query = "" {
        didSet { if query != oldValue { queryChanged() } }
    }
    private(set) var entries: [ClipboardEntry] = []
    /// Days by the index of the entry they stand above.
    private(set) var headers: [Int: String] = [:]
    private(set) var selection = 0 {
        didSet { updatePreview() }
    }
    private(set) var preview: ClipboardPreview?
    /// Whether Sift may paste, or only copy.
    private(set) var canPaste = false
    /// The app to paste into.
    private(set) var activeApp: String?

    /// macOS keeps Sift from recording, so new entries are missing.
    var isBlocked: Bool { recorder.isBlocked }

    @ObservationIgnored private let recorder: ClipboardRecorder

    init(recorder: ClipboardRecorder) {
        self.recorder = recorder
        recorder.onChange = { [weak self] in self?.reload() }
    }

    func reset() {
        canPaste = Paster.isAllowed
        activeApp = NSWorkspace.shared.frontmostApplication?.localizedName
        recorder.refresh()
        recorder.recordChange()
        query = ""
        queryChanged()
    }

    func select(_ index: Int) {
        selection = index
    }

    func moveSelection(by offset: Int) {
        guard !entries.isEmpty else { return }
        selection = (selection + offset + entries.count) % entries.count
    }

    /// Returns false if nothing is selected.
    func copySelection() -> Bool {
        guard entries.indices.contains(selection) else { return false }
        do {
            return try recorder.copy(entries[selection].id)
        } catch {
            logger.error("Could not copy an entry: \(error.localizedDescription)")
            return false
        }
    }

    func removeSelection() {
        guard entries.indices.contains(selection) else { return }
        do {
            try recorder.history.remove(id: entries[selection].id)
        } catch {
            logger.error("Could not remove an entry: \(error.localizedDescription)")
            return
        }
        load()
        selection = min(selection, max(entries.count - 1, 0))
    }

    private func queryChanged() {
        load()
        selection = 0
    }

    /// Keeps a selection the user has moved on the same entry.
    private func reload() {
        let selected = selection > 0 && entries.indices.contains(selection) ? entries[selection].id : nil
        load()
        selection = entries.firstIndex { $0.id == selected } ?? 0
    }

    /// Set the selection afterwards, which reads the preview again.
    private func load() {
        preview = nil  // A new entry can have the id of the one it replaced.
        do {
            entries = try recorder.history.search(query: query, limit: Self.maxEntries)
        } catch {
            logger.error("Could not read the clipboard history: \(error.localizedDescription)")
            entries = []
        }
        headers = entries.map { $0.copiedDate.formattedDay }.groupStarts
    }

    private func updatePreview() {
        guard entries.indices.contains(selection) else {
            preview = nil
            return
        }
        // Moving through the list mustn't read the same entry twice.
        guard preview?.id != entries[selection].id else { return }
        do {
            preview = try ClipboardPreview(entry: entries[selection], history: recorder.history)
        } catch {
            logger.error("Could not read an entry: \(error.localizedDescription)")
            preview = nil
        }
    }
}
