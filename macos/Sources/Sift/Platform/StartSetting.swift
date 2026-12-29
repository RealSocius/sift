import Foundation

/// Whether Sift shows favorites and recent items before the user types.
enum StartSetting {
    static let key = "showsStart"

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
