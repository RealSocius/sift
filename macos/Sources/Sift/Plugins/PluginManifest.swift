import AppKit

/// The plugin.json in a plugin's folder.
struct PluginManifest: Decodable {
    struct Command: Decodable {
        let id: String
        let name: String
        /// Name of an SF Symbol.
        let symbol: String?
        /// The program and its arguments.
        let run: [String]
    }

    let name: String
    /// Shown instead of the symbols of the commands.
    let image: PluginImage?
    let commands: [Command]
    /// Described like commands, but Sift runs them itself if the user turns them on.
    let widgets: [Command]?

    var imageProblem: String? {
        guard let image, image.image == nil else { return nil }
        return "Its “image” isn’t a picture in its folder."
    }

    /// Without a folder, such as before the plugin is installed, its picture isn't loaded.
    static func read(_ data: Data, in folder: URL?) throws -> PluginManifest {
        let decoder = JSONDecoder()
        decoder.userInfo[PluginImage.foldersKey] = [folder].compactMap(\.self)
        let manifest = try decoder.decode(PluginManifest.self, from: data)
        for (kind, commands) in [("command", manifest.commands), ("widget", manifest.widgets ?? [])] {
            guard Set(commands.map(\.id)).count == commands.count else {
                throw PluginError("Two \(kind)s have the same id.")
            }
            guard commands.allSatisfy({ !$0.run.isEmpty }) else {
                throw PluginError("A \(kind) has nothing to run.")
            }
        }
        return manifest
    }
}

/// A plugin in the user's plugin folder.
struct InstalledPlugin: Identifiable {
    let folder: URL
    /// The folder's, if the plugin.json can't be read.
    let name: String
    let commandNames: [String]
    /// What is wrong with the plugin.json or its picture.
    let problem: String?
    /// Whether it may get updates.
    let hasRepository: Bool

    var id: String { folder.lastPathComponent }
}

/// A command or widget of a plugin, ready to run.
struct PluginCommand: Hashable {
    /// Tells apart those of different plugins.
    let id: String
    let name: String
    let pluginName: String
    let symbol: String
    let image: NSImage?
    let folder: URL
    let run: [String]

    /// The name of the plugin's folder.
    var pluginID: String { folder.lastPathComponent }
}
