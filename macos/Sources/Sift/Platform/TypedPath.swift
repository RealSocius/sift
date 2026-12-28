import Foundation

/// Search text that is a path, such as `~/Developer`.
enum TypedPath {
    /// The full path, or nil if `text` isn't one.
    static func expand(_ text: String) -> String? {
        let text = trimmed(text)
        if text.hasPrefix("/") { return text }
        guard text == "~" || text.hasPrefix("~/") else { return nil }
        return NSHomeDirectory() + text.dropFirst()
    }

    /// What to put in the search field for `path`, with `~` if `text` uses it.
    static func complete(_ text: String, with path: String, isFolder: Bool) -> String {
        let completed = trimmed(text).hasPrefix("~") ? (path as NSString).abbreviatingWithTildeInPath : path
        return isFolder ? completed + "/" : completed
    }

    /// Only the start, because names can contain a space that is still followed by more.
    private static func trimmed(_ text: String) -> String {
        String(text.drop(while: \.isWhitespace))
    }
}
