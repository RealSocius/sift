import Foundation

/// Whether Sift shows favorites and suggestions before the user types.
enum SuggestionSetting {
    static let key = "showsSuggestions"

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
