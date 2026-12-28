import AppKit
import Carbon.HIToolbox

/// The window for searching and opening things.
final class SearchPanel: FloatingPanel {
    private static let width: CGFloat = 640

    private let model: SearchModel

    init(model: SearchModel) {
        self.model = model
        super.init(width: Self.width, height: SearchView.height(rows: 0, headers: 0))
        setContent(SearchView(model: model) { [weak self] in self?.activate(inFinder: $0) })
        model.onResultsChanged = { [weak self] in self?.fitToResults() }
    }

    override func show() {
        let started = ContinuousClock.now
        model.reset()
        super.show()
        logger.debug("Panel shown in \(String(describing: ContinuousClock.now - started))")
    }

    override func handleKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_DownArrow: model.moveSelection(by: 1)
        case kVK_UpArrow: model.moveSelection(by: -1)
        case kVK_Return, kVK_ANSI_KeypadEnter: activate(inFinder: event.modifierFlags.contains(.command))
        case kVK_Tab: return completePath()
        case _ where isCopyPath(event): if model.copySelectionPath() { hide() }
        default: return super.handleKey(event)
        }
        return true
    }

    /// Finder's shortcut for the same.
    private func isCopyPath(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection([.command, .option, .control, .shift]) == [.command, .option]
            && event.charactersIgnoringModifiers?.lowercased() == "c"
    }

    private func completePath() -> Bool {
        guard model.completeSelection() else { return false }
        // Once the field shows the new text.
        DispatchQueue.main.async { [weak self] in
            (self?.firstResponder as? NSTextView)?.moveToEndOfDocument(nil)
        }
        return true
    }

    private func activate(inFinder: Bool) {
        if inFinder ? model.revealSelection() : model.activateSelection() { hide() }
    }

    private func fitToResults() {
        resize(toHeight: SearchView.height(rows: model.results.count, headers: model.headers.count))
    }
}
