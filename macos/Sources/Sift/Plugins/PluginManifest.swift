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
    /// Described like commands, but Sift runs them itself if the user turns them on.
    let widgets: [Command]?
}

/// A command or widget of a plugin, ready to run.
struct PluginCommand: Hashable {
    /// Tells apart those of different plugins.
    let id: String
    let name: String
    let pluginName: String
    let symbol: String
    let folder: URL
    let run: [String]

    /// The name of the plugin's folder.
    var pluginID: String { folder.lastPathComponent }
}
