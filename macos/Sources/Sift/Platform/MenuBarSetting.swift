import Foundation

/// Whether Sift has an icon in the menu bar.
enum MenuBarSetting {
    static let key = "showsMenuBarIcon"

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
