import AppKit
import Carbon.HIToolbox

/// The window for the commands of plugins.
final class PluginPanel: FloatingPanel {
    private let model: PluginModel
    /// Called when the user goes back from the first page.
    private let onLeave: () -> Void

    init(model: PluginModel, onLeave: @escaping () -> Void) {
        self.model = model
        self.onLeave = onLeave
        super.init()
        setContent(PluginView(
            model: model,
            onBack: { [weak self] in self?.goBack() },
            onClose: { [weak self] in self?.hide() }
        ))
        model.onFinish = { [weak self] in self?.hide() }
    }

    func show(_ command: PluginCommand) {
        model.open(command)
        show()
    }

    override func hide() {
        super.hide()
        model.close()
    }

    /// A form stays open, so that the user can fetch a password elsewhere.
    override var hidesWhenInactive: Bool {
        if case .form = model.page?.content { false } else { true }
    }

    override func handleKey(_ event: NSEvent) -> Bool {
        if model.overlay != nil {
            handleOverlayKey(event)
            return true
        }
        if case .form(let form) = model.page?.content, handleSuggestionKey(event, in: form) { return true }
        if Int(event.keyCode) == kVK_Escape {
            goBack()
            return true
        }
        if event.isShortcut("r", .command) {
            model.reload()
            return true
        }
        switch model.page?.content {
        case .list(let list): return handleActionKey(event) || handleListKey(event, in: list)
        case .text: return handleActionKey(event)
        case .form: return handleFormKey(event)
        case nil: return super.handleKey(event)
        }
    }

    private func goBack() {
        guard !model.goBack() else { return }
        hide()
        onLeave()
    }

    private func handleOverlayKey(_ event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_DownArrow: model.moveActionSelection(by: 1)
        case kVK_UpArrow: model.moveActionSelection(by: -1)
        case _ where isMenuOpen && performShortcut(event): break
        case kVK_Return, kVK_ANSI_KeypadEnter: model.acceptOverlay()
        case kVK_Escape: model.dismissOverlay()
        case _ where event.isShortcut("k", .command): model.dismissOverlay()
        default: break
        }
    }

    private func handleActionKey(_ event: NSEvent) -> Bool {
        if event.isShortcut("k", .command) {
            model.toggleActions()
            return true
        }
        if performShortcut(event) { return true }
        guard Self.isReturn(event) else { return false }
        model.perform(at: 0)
        return true
    }

    /// What the keys do whether or not the menu is open. Not Return alone,
    /// which depends on that.
    private func performShortcut(_ event: NSEvent) -> Bool {
        // Keys that work alone belong to the text once there is some.
        let isTextKey = isTyping && !isMenuOpen && event.modifierFlags.isDisjoint(with: [.command, .option, .control])
        guard !isTextKey, let index = model.currentActions.index(for: event) else { return false }
        model.perform(at: index)
        return true
    }

    private var isMenuOpen: Bool {
        if case .actions = model.overlay { true } else { false }
    }

    private var isTyping: Bool {
        if case .list(let list) = model.page?.content { !list.query.isEmpty } else { false }
    }

    private static func isReturn(_ event: NSEvent) -> Bool {
        [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode))
    }

    private func handleListKey(_ event: NSEvent, in list: PluginListModel) -> Bool {
        switch Int(event.keyCode) {
        case kVK_DownArrow: list.moveSelection(by: 1)
        case kVK_UpArrow: list.moveSelection(by: -1)
        default: return false
        }
        return true
    }

    private func handleSuggestionKey(_ event: NSEvent, in form: PluginFormModel) -> Bool {
        if form.suggestions.isEmpty {
            return Int(event.keyCode) == kVK_DownArrow && form.showAllSuggestions()
        }
        switch Int(event.keyCode) {
        case kVK_DownArrow: form.moveSuggestion(by: 1)
        case kVK_UpArrow: form.moveSuggestion(by: -1)
        case kVK_Escape: form.hideSuggestions()
        case kVK_Return where !event.modifierFlags.contains(.command):
            form.acceptSuggestion(at: form.highlightedSuggestion)
        default: return false
        }
        return true
    }

    /// Return alone starts a new line in some fields.
    private func handleFormKey(_ event: NSEvent) -> Bool {
        guard Self.isReturn(event), event.modifierFlags.contains(.command) else { return false }
        model.submit()
        return true
    }
}

extension [PluginAction] {
    /// The one with these keys as its shortcut, or the second for Command-Return.
    func index(for event: NSEvent) -> Int? {
        let index = firstIndex { action in
            action.shortcut.map { event.isShortcut($0.character, $0.modifiers) } ?? false
        }
        if let index { return index }
        let isReturn = [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode))
        return isReturn && event.modifierFlags.contains(.command) ? 1 : nil
    }
}
