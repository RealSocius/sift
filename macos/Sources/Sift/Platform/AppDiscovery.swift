import Foundation
import SiftBridge

enum AppDiscovery {
    private static let folders = [
        // Holds the real Safari. Must come first: /Applications only has a link
        // to it, whose icon carries an alias badge.
        "/System/Cryptexes/App/System/Applications",
        "/Applications",
        "/System/Applications",
        NSHomeDirectory() + "/Applications",
    ]
    /// Its folder is full of internal helpers, so Finder is listed by itself.
    private static let extraApps = ["/System/Library/CoreServices/Finder.app"]

    static func installedApps() -> [AppEntry] {
        var seen = Set<String>()
        return (folders.flatMap { apps(in: $0, depth: 2) } + extraApps).compactMap { path in
            // Keeps the first copy of an app found in several folders.
            let id = Bundle(path: path)?.bundleIdentifier ?? path
            guard seen.insert(id).inserted else { return nil }
            var name = FileManager.default.displayName(atPath: path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            return AppEntry(name: name, path: path)
        }
    }

    /// Looks into subfolders such as Utilities, but never inside an app.
    private static func apps(in folder: String, depth: Int) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.filter { !$0.hasPrefix(".") }.sorted().flatMap { name -> [String] in
            let path = folder + "/" + name
            if name.hasSuffix(".app") { return [path] }
            return depth > 1 ? apps(in: path, depth: depth - 1) : []
        }
    }
}
