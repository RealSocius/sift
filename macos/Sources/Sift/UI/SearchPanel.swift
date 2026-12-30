import AppKit
import Carbon.HIToolbox

/// The window for searching and opening things.
final class SearchPanel: FloatingPanel {
    private let model: SearchModel
    private let answers = AnswerModel()

    init(model: SearchModel) {
        self.model = model
        super.init()
        setContent(SearchView(model: model, answers: answers) { [weak self] in self?.perform($0) })
        model.onLayoutChanged = { [weak self] in self?.fitToContent() }
        answers.onLayoutChanged = { [weak self] in self?.fitToContent() }
    }

    override func show() {
        let started = ContinuousClock.now
        // A conversation the user only clicked away from is still there.
        if answers.isOpen { answers.keep() } else { model.reset() }
        super.show()
        logger.debug("Panel shown in \(String(describing: ContinuousClock.now - started))")
    }

    override func hide() {
        super.hide()
        answers.expireLater()
    }

    override func handleKey(_ event: NSEvent) -> Bool {
        if answers.isOpen { return handleAnswerKey(event) }
        if let selectedAction = model.selectedAction {
            handleMenuKey(event, selectedAction: selectedAction)
            return true
        }
        switch Int(event.keyCode) {
        case kVK_DownArrow: model.moveSelection(by: 1)
        case kVK_UpArrow: model.moveSelection(by: -1)
        case kVK_Return, kVK_ANSI_KeypadEnter: perform(shortcutAction(for: event) ?? .open)
        case kVK_Tab: return completePath() || ask()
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
        moveCursorToEnd()
        return true
    }

    private func ask() -> Bool {
        guard AnswerModel.canAsk(model.query) else { return false }
        answers.ask(model.query)
        return true
    }

    private func handleAnswerKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Escape:
            answers.close()
            moveCursorToEnd()
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab:
            if !answers.draft.isEmpty {
                answers.ask(answers.draft)
            } else if Int(event.keyCode) != kVK_Tab, !answers.isAnswering, answers.copyAnswer() {
                hide()
                answers.close()
            }
        case kVK_DownArrow: scrollAnswers(by: 60)
        case kVK_UpArrow: scrollAnswers(by: -60)
        default: return super.handleKey(event)
        }
        return true
    }

    private func scrollAnswers(by distance: CGFloat) {
        guard let scrollView = contentView?.firstScrollView, let content = scrollView.documentView else { return }
        let clip = scrollView.contentView
        let y = min(max(clip.bounds.minY + distance, 0), max(content.frame.height - clip.bounds.height, 0))
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
        scrollView.reflectScrolledClipView(clip)
    }

    /// Once the field shows its new text.
    private func moveCursorToEnd() {
        DispatchQueue.main.async { [weak self] in
            (self?.firstResponder as? NSTextView)?.moveToEndOfDocument(nil)
        }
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
        resize(toHeight: answers.isOpen
            ? Self.size.height
            : SearchView.height(for: model, atMost: Self.size.height))
    }
}

private extension NSView {
    var firstScrollView: NSScrollView? {
        self as? NSScrollView ?? subviews.lazy.compactMap(\.firstScrollView).first
    }
}
