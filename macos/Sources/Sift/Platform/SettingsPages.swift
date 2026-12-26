import AppKit
import IOKit.ps
import SiftBridge
import UniformTypeIdentifiers

/// The pages of System Settings. Each is an extension that macOS ships.
enum SettingsPages {
    private static let folder = "/System/Library/ExtensionKit/Extensions"
    /// Pages macOS shows only at times, such as with a disc drive attached.
    private static let unreliable: Set<String> = [
        "com.apple.CD-DVD-Settings.extension",
        "com.apple.ClassKit-Settings.extension",
        "com.apple.Classroom-Settings.extension",
        "com.apple.FollowUpSettings.FollowUpSettingsExtension",
        "com.apple.Game-Controller-Settings.extension",
        "com.apple.HeadphoneSettings",
        "com.apple.Touch-Settings.extension",
    ]

    private static let battery = "com.apple.Battery-Settings.extension"

    static func all() -> [SettingsPage] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.sorted().filter { $0.hasSuffix(".appex") }.compactMap { page(at: folder + "/" + $0) }
    }

    /// Opens the page whose extension is at `path`. Returns false if it is gone.
    static func open(_ path: String) -> Bool {
        guard let id = Bundle(path: path)?.bundleIdentifier,
              let url = URL(string: "x-apple.systempreferences:" + id) else { return false }
        return NSWorkspace.shared.open(url)
    }

    static func icon(_ path: String) -> NSImage {
        // The one page whose extension has no icon of its own.
        if Bundle(path: path)?.bundleIdentifier == battery,
           let type = UTType("com.apple.graphic-icon." + (hasBattery ? "battery" : "energy")) {
            return NSWorkspace.shared.icon(for: type)
        }
        return NSWorkspace.shared.icon(forFile: path)
    }

    private static func page(at path: String) -> SettingsPage? {
        guard let info = plist(path + "/Contents/Info.plist"),
              let id = info["CFBundleIdentifier"] as? String, !unreliable.contains(id),
              let kind = info["EXAppExtensionAttributes"] as? [String: Any],
              kind["EXExtensionPointIdentifier"] as? String == "com.apple.Settings.extension.ui",
              let attributes = kind["SettingsExtensionAttributes"] as? [String: Any],
              attributes["allowsXAppleSystemPreferencesURLScheme"] as? Bool == true else { return nil }

        // People search in any language they use, and often in English.
        var file = "InfoPlist", key = "CFBundleDisplayName"
        if id == battery {
            // Named after what the Mac has.
            file = "Localizable"
            key = hasBattery ? "BATTERY_PREF_TITLE" : "ENERGY_SAVER_PREF_TITLE"
        }
        let table = plist(path + "/Contents/Resources/\(file).loctable") ?? [:]
        var names: [String] = []
        for language in Locale.preferredLanguages + ["en"] {
            let match = Bundle.preferredLocalizations(from: Array(table.keys), forPreferences: [language]).first
            let translated = match.flatMap { table[$0] as? [String: Any] }?[key] as? String
            guard let name = (translated ?? info["CFBundleDisplayName"] as? String)?
                // Apple's non-breaking spaces and hyphens can't be typed.
                .replacingOccurrences(of: "\u{a0}", with: " ")
                .replacingOccurrences(of: "\u{2011}", with: "-") else { continue }
            if !names.contains(name) { names.append(name) }
        }
        guard let name = names.first else { return nil }
        return SettingsPage(name: name, otherNames: Array(names.dropFirst()), path: path)
    }

    private static var hasBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [Any] else { return false }
        return !sources.isEmpty
    }

    private static func plist(_ path: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }
}
