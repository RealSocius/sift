import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A window that takes keyboard input without activating Sift, so the app
/// underneath stays frontmost.
class FloatingPanel: NSPanel {
    init(width: CGFloat, height: CGFloat) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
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

    /// Returns false for keys that belong to the text field.
    func handleKey(_ event: NSEvent) -> Bool {
        guard Int(event.keyCode) == kVK_Escape else { return false }
        hide()
        return true
    }

    /// Grows downwards, keeping the search field still.
    func resize(toHeight height: CGFloat) {
        var newFrame = frame
        newFrame.origin.y = frame.maxY - height
        newFrame.size.height = height
        setFrame(newFrame, display: true)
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

extension NSEvent {
    /// Whether the keys are exactly these, in any keyboard layout.
    func isShortcut(_ character: String, _ modifiers: ModifierFlags) -> Bool {
        modifierFlags.intersection([.command, .option, .control, .shift]) == modifiers
            && charactersIgnoringModifiers?.lowercased() == character
    }
}
