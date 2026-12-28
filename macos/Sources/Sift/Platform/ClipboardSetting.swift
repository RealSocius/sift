import Foundation

/// Whether Sift remembers what the user copies.
enum ClipboardSetting {
    static let key = "keepsClipboard"

    static var isOn: Bool {
        UserDefaults.standard.bool(forKey: key)
    }
}
