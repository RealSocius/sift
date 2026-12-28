import Foundation

/// Whether Sift remembers what the user copies.
enum ClipboardSetting {
    static let key = "keepsClipboard"

    /// Where macOS lets the user decide who may read the clipboard.
    static let systemSettings =
        "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Pasteboard"

    static var isOn: Bool {
        UserDefaults.standard.bool(forKey: key)
    }
}
