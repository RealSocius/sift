import AppKit

extension NSPasteboard {
    /// `html` is for apps that support formatting.
    func replaceContents(with text: String, html: String? = nil) {
        clearContents()
        setString(text, forType: .string)
        if let html { setString(html, forType: .html) }
    }
}
