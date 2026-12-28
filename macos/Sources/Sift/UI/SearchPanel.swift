import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The floating search window. It takes keyboard input without activating
/// Sift, so the app underneath stays frontmost.
final class SearchPanel: NSPanel {
    private let model: SearchModel

    init(model: SearchModel) {
        self.model = model
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: SearchView.width, height: SearchView.height(rows: 0, headers: 0)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        animationBehavior = .none
        let content = NSHostingView(rootView: SearchView(model: model) { [weak self] in self?.activate(inFinder: $0) })
        content.sizingOptions = []  // The panel sets its own size.
        contentView = content
        model.onResultsChanged = { [weak self] in self?.fitToResults() }
    }

    // Borderless windows refuse keyboard input by default.
    override var canBecomeKey: Bool { true }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        let started = ContinuousClock.now
        model.reset()
        moveToActiveScreen()
        makeKeyAndOrderFront(nil)
        logger.debug("Panel shown in \(String(describing: ContinuousClock.now - started))")
    }

    func hide() {
        orderOut(nil)
    }

    /// Clicking elsewhere dismisses the panel.
    override func resignKey() {
        super.resignKey()
        hide()
    }

    /// Handles navigation before the text field sees it.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !isComposingText, handleKey(event) { return }
        super.sendEvent(event)
    }

    /// While an input method is composing, these keys belong to it.
    private var isComposingText: Bool {
        (firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_DownArrow: model.moveSelection(by: 1)
        case kVK_UpArrow: model.moveSelection(by: -1)
        case kVK_Return, kVK_ANSI_KeypadEnter: activate(inFinder: event.modifierFlags.contains(.command))
        case kVK_Escape: hide()
        case kVK_Tab: return completePath()
        default:
            guard isCopyPath(event) else { return false }
            if model.copySelectionPath() { hide() }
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

    private func moveToActiveScreen() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? .main else { return }
        let area = screen.visibleFrame
        let height = SearchView.height(rows: model.results.count, headers: model.headers.count)
        let top = area.maxY - area.height * 0.2
        setFrame(
            NSRect(x: area.midX - SearchView.width / 2, y: top - height, width: SearchView.width, height: height),
            display: true
        )
    }

    /// Grows downwards, keeping the search field still.
    private func fitToResults() {
        let height = SearchView.height(rows: model.results.count, headers: model.headers.count)
        var newFrame = frame
        newFrame.origin.y = frame.maxY - height
        newFrame.size.height = height
        setFrame(newFrame, display: true)
    }
}
