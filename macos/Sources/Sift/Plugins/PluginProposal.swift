import Foundation

/// A plugin, or a new version of one, that waits for the user to agree.
struct PluginProposal: Identifiable {
    enum Kind {
        /// With its address, and the folder it was downloaded to, where Sift
        /// doesn't look for plugins.
        case installation(address: String, download: URL)
        /// With everything that changed.
        case update(changes: String)
    }

    struct Command: Identifiable {
        enum Change {
            case new, changed
        }

        let id: String
        let name: String
        let run: String
        /// Nil if it stays the same, or if the whole plugin is new.
        let change: Change?
    }

    /// The name of the plugin's folder.
    let pluginID: String
    let name: String
    /// Agreeing covers this version only.
    let commit: String
    let commands: [Command]
    let kind: Kind

    var id: String { "\(pluginID)@\(commit)" }

    init(pluginID: String, manifest: PluginManifest, commit: String, address: String, download: URL) {
        self.pluginID = pluginID
        name = manifest.name
        self.commit = commit
        commands = Self.commands(of: manifest)
        kind = .installation(address: address, download: download)
    }

    /// `current` is nil if the version in use has a broken plugin.json.
    init(pluginID: String, current: PluginManifest?, manifest: PluginManifest, commit: String, changes: String) {
        self.pluginID = pluginID
        name = manifest.name
        self.commit = commit
        let old = Dictionary(uniqueKeysWithValues: (current.map(Self.commands) ?? []).map { ($0.id, $0.run) })
        commands = Self.commands(of: manifest).map { command in
            let change: Command.Change? = old[command.id] == nil ? .new : old[command.id] == command.run ? nil : .changed
            return Command(id: command.id, name: command.name, run: command.run, change: change)
        }
        kind = .update(changes: changes)
    }

    /// Everything Sift would run, so also the widgets.
    private static func commands(of manifest: PluginManifest) -> [Command] {
        let widgets = (manifest.widgets ?? []).map { (id: "widget:\($0.id)", name: "\($0.name) (widget)", run: $0.run) }
        return (manifest.commands.map { (id: "command:\($0.id)", name: $0.name, run: $0.run) } + widgets).map {
            Command(id: $0.id, name: $0.name, run: $0.run.joined(separator: " "), change: nil)
        }
    }
}
