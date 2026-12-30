import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A window that takes keyboard input without activating Sift, so the app
/// underneath stays frontmost.
class FloatingPanel: NSPanel {
    /// The same for all, so that going from one to another feels like one window.
    static let size = NSSize(width: 780, height: 540)

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.size),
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
        isMovableByWindowBackground = true
    }

    func setContent(_ view: some View) {
        let content = NSHostingView(rootView: view)
        content.sizingOptions = []  // The panel sets its own size.
        contentView = content
    }

    // Borderless windows refuse keyboard input by default.
    override var canBecomeKey: Bool { true }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        moveToActiveScreen()
        makeKeyAndOrderFront(nil)
        focusTextField()
    }

    func hide() {
        orderOut(nil)
    }

    /// Whether clicking elsewhere dismisses the panel.
    var hidesWhenInactive: Bool { true }

    override func resignKey() {
        super.resignKey()
        if hidesWhenInactive { hide() }
    }

    /// Handles navigation before the text field sees it.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if !isComposingText, handleKey(event) { return }
            focusTextField()
        }
        super.sendEvent(event)
    }

    /// Returns false for keys that belong to the text field.
    func handleKey(_ event: NSEvent) -> Bool {
        guard Int(event.keyCode) == kVK_Escape else { return false }
        hide()
        return true
    }

    /// Grows downwards, keeping the search field still.
    func resize(toHeight height: CGFloat) {
        guard frame.height != height else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
    }

    /// SwiftUI sometimes leaves the keyboard nowhere, such as after a click on
    /// a row, and typing would do nothing.
    private func focusTextField() {
        guard firstResponder === self || firstResponder === contentView,
              let field = contentView?.firstTextField else { return }
        makeFirstResponder(field)
        // Otherwise the next letter would replace what is there.
        field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
    }

    /// While an input method is composing, keys belong to it.
    private var isComposingText: Bool {
        (firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }

    private func moveToActiveScreen() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? .main else { return }
        let area = screen.visibleFrame
        let top = area.maxY - area.height * 0.2
        setFrameOrigin(NSPoint(x: area.midX - frame.width / 2, y: top - frame.height))
    }
}

private extension NSView {
    var firstTextField: NSTextField? {
        if let field = self as? NSTextField, field.isEditable { return field }
        return subviews.lazy.compactMap(\.firstTextField).first
    }
}

extension NSEvent {
    /// Whether the keys are exactly these, in any keyboard layout.
    func isShortcut(_ character: String, _ modifiers: ModifierFlags) -> Bool {
        modifierFlags.intersection([.command, .option, .control, .shift]) == modifiers
            && charactersIgnoringModifiers?.lowercased() == character
    }
}
