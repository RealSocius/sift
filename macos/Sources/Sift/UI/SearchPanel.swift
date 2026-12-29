import AppKit
import Carbon.HIToolbox

/// The window for searching and opening things.
final class SearchPanel: FloatingPanel {
    private let model: SearchModel

    init(model: SearchModel) {
        self.model = model
        super.init()
        setContent(SearchView(model: model) { [weak self] in self?.perform($0) })
        model.onLayoutChanged = { [weak self] in self?.fitToContent() }
    }

    override func show() {
        let started = ContinuousClock.now
        model.reset()
        super.show()
        logger.debug("Panel shown in \(String(describing: ContinuousClock.now - started))")
    }

    override func handleKey(_ event: NSEvent) -> Bool {
        if let selectedAction = model.selectedAction {
            handleMenuKey(event, selectedAction: selectedAction)
            return true
        }
        switch Int(event.keyCode) {
        case kVK_DownArrow: model.moveSelection(by: 1)
        case kVK_UpArrow: model.moveSelection(by: -1)
        case kVK_Return, kVK_ANSI_KeypadEnter: perform(shortcutAction(for: event) ?? .open)
        case kVK_Tab: return completePath()
        case _ where event.isShortcut("k", .command): model.toggleActions()
        default:
            guard let action = shortcutAction(for: event) else { return super.handleKey(event) }
            perform(action)
        }
        return true
    }

    /// What the keys do whether or not the menu is open. Nil for Return alone,
    /// which depends on that.
    private func shortcutAction(for event: NSEvent) -> SearchAction? {
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter: event.modifierFlags.contains(.command) ? .showInFinder : nil
        case _ where event.isShortcut("c", [.command, .option]): .copyPath
        case _ where event.isShortcut("f", [.command, .shift]): .addFavorite
        default: nil
        }
    }

    private func completePath() -> Bool {
        guard model.completeSelection() else { return false }
        // Once the field shows the new text.
        DispatchQueue.main.async { [weak self] in
            (self?.firstResponder as? NSTextView)?.moveToEndOfDocument(nil)
        }
        return true
    }

    private func handleMenuKey(_ event: NSEvent, selectedAction: Int) {
        switch Int(event.keyCode) {
        case kVK_DownArrow: model.moveActionSelection(by: 1)
        case kVK_UpArrow: model.moveActionSelection(by: -1)
        case kVK_Return, kVK_ANSI_KeypadEnter: perform(shortcutAction(for: event) ?? model.actions[selectedAction])
        case kVK_Escape: model.toggleActions()
        case _ where event.isShortcut("k", .command): model.toggleActions()
        default: if let action = shortcutAction(for: event) { perform(action) }
        }
    }

    private func perform(_ action: SearchAction) {
        if model.selectedAction != nil { model.toggleActions() }
        switch action {
        case .open: if model.activateSelection() { hide() }
        case .showInFinder: if model.revealSelection() { hide() }
        case .copyPath: if model.copySelectionPath() { hide() }
        case .addFavorite, .removeFavorite: if !model.toggleFavorite() { NSSound.beep() }
        }
    }

    private func fitToContent() {
        resize(toHeight: SearchView.height(for: model, atMost: Self.size.height))
    }
}
