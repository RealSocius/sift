import AppKit

/// Apps whose copies Sift doesn't remember, by bundle identifier.
enum IgnoredApps {
    static let key = "clipboardIgnoredApps"

    /// Password managers mark what they copy, but not all do it every time.
    private static let standard = [
        "com.1password.1password",
        "com.apple.Passwords",
        "com.apple.keychainaccess",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
    ]

    static var saved: [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? standard
    }

    static func add(_ id: String) {
        guard !saved.contains(id) else { return }
        UserDefaults.standard.set(saved + [id], forKey: key)
    }

    static func remove(_ id: String) {
        UserDefaults.standard.set(saved.filter { $0 != id }, forKey: key)
    }
}

/// An ignored app as the settings show it.
struct IgnoredApp: Identifiable {
    let id: String
    let name: String

    /// Nil if the app isn't installed. It stays ignored in case it comes back.
    init?(id: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        self.id = id
        name = FileManager.default.displayName(atPath: url.path)
    }

    static func installed() -> [IgnoredApp] {
        IgnoredApps.saved.compactMap(IgnoredApp.init)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
