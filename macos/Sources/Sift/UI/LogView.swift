import AppKit
import SwiftUI

/// Long text that can be scrolled and selected. Follows the end if it grows,
/// unless the user has scrolled up.
struct LogView: NSViewRepresentable {
    let text: String
    /// False to start at the top and stay there.
    var followsEnd = true

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.isEditable = false
        textView.drawsBackground = false
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.textContainerInset = NSSize(width: PanelLayout.contentInset - 5, height: 4)  // It adds 5 itself.
        textView.setAccessibilityLabel("Text")
        DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        let isAtEnd = scrollView.contentView.bounds.maxY >= textView.frame.maxY - 40
        textView.string = text
        if followsEnd, isAtEnd { textView.scrollToEndOfDocument(nil) }
    }
}
