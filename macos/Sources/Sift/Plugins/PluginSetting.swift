import Foundation

/// Whether Sift may run the plugins the user has added.
enum PluginSetting {
    static let key = "allowsPlugins"

    static var isOn: Bool {
        UserDefaults.standard.bool(forKey: key)
    }
}
