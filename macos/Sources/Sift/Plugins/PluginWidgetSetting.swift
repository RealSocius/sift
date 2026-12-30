import Foundation

/// The widgets the user has turned on. Others never run.
enum PluginWidgetSetting {
    /// As many as fit beside each other.
    static let maxCount = 3
    private static let key = "shownPluginWidgets"

    static var shown: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: key) }
    }
}
