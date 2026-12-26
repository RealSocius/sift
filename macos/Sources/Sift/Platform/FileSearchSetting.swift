import Foundation

/// Whether results include files, or only apps and calculations.
enum FileSearchSetting {
    static let key = "searchFiles"

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
