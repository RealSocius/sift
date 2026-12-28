import AppKit
import Carbon.HIToolbox

/// The window with what the user copied.
final class ClipboardPanel: FloatingPanel {
    /// Wider than the search, to fit the preview.
    private static let width: CGFloat = 760
    private static let height: CGFloat = 480

    private let model: ClipboardModel

    init(model: ClipboardModel) {
        self.model = model
        super.init(width: Self.width, height: Self.height)
        setContent(ClipboardView(model: model) { [weak self] in self?.activate(copiesOnly: $0) })
    }

    override func show() {
        model.reset()
        super.show()
    }

    override func handleKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_DownArrow: model.moveSelection(by: 1)
        case kVK_UpArrow: model.moveSelection(by: -1)
        case kVK_Return, kVK_ANSI_KeypadEnter: activate(copiesOnly: event.modifierFlags.contains(.command))
        case _ where isRemove(event): model.removeSelection()
        default: return super.handleKey(event)
        }
        return true
    }

    /// Control, because ⌘X cuts text in the search field.
    private func isRemove(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection([.command, .option, .control, .shift]) == .control
            && event.charactersIgnoringModifiers?.lowercased() == "x"
    }

    private func activate(copiesOnly: Bool) {
        guard model.copySelection() else { return }
        hide()
        if model.canPaste, !copiesOnly { Paster.paste() }
    }
}
