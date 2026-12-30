import Foundation
import Observation

/// Finds the plugins in the user's plugin folder.
@Observable
final class PluginLibrary {
    struct Problem: Identifiable {
        let plugin: String
        let reason: String

        var id: String { plugin }
    }

    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/sift/plugins")

    private(set) var commands: [PluginCommand] = []
    private(set) var widgets: [PluginCommand] = []
    private(set) var pluginNames: [String] = []
    private(set) var problems: [Problem] = []

    /// Reads the folder again. Finds nothing while plugins are off.
    func reload() {
        commands = []
        widgets = []
        pluginNames = []
        problems = []
        guard PluginSetting.isOn else { return }
        for folder in Self.pluginFolders() {
            do {
                let manifest = try Self.readManifest(in: folder)
                pluginNames.append(manifest.name)
                commands += Self.makeCommands(manifest.commands, kind: "plugin", of: manifest, in: folder)
                widgets += Self.makeCommands(manifest.widgets ?? [], kind: "widget", of: manifest, in: folder)
            } catch {
                problems.append(Problem(plugin: folder.lastPathComponent, reason: PluginDecoding.explain(error)))
            }
        }
    }

    static func createFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private static func pluginFolders() -> [URL] {
        // Missing until the user adds the first plugin.
        let contents = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )
        return (contents ?? [])
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("plugin.json").path) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func readManifest(in folder: URL) throws -> PluginManifest {
        let data = try Data(contentsOf: folder.appendingPathComponent("plugin.json"))
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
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

    private static func makeCommands(
        _ commands: [PluginManifest.Command], kind: String, of manifest: PluginManifest, in folder: URL
    ) -> [PluginCommand] {
        commands.map { command in
            PluginCommand(
                id: "\(kind):\(folder.lastPathComponent)/\(command.id)",
                name: command.name,
                pluginName: manifest.name,
                symbol: command.symbol ?? "puzzlepiece.extension",
                folder: folder,
                run: command.run
            )
        }
    }
}
