import Foundation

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
    let commands: [Command]

    static func read(_ data: Data) throws -> PluginManifest {
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
        guard Set(manifest.commands.map(\.id)).count == manifest.commands.count else {
            throw PluginError("Two commands have the same id.")
        }
        guard manifest.commands.allSatisfy({ !$0.run.isEmpty }) else {
            throw PluginError("A command has nothing to run.")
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
    /// What is wrong with the plugin.json.
    let problem: String?
    /// Whether it may get updates.
    let hasRepository: Bool

    var id: String { folder.lastPathComponent }
}

/// A command of a plugin, ready to run.
struct PluginCommand: Hashable {
    /// Tells apart commands of different plugins.
    let id: String
    let name: String
    let pluginName: String
    let symbol: String
    let folder: URL
    let run: [String]

    /// The name of the plugin's folder.
    var pluginID: String { folder.lastPathComponent }
}
