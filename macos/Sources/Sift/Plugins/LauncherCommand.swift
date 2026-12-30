import SiftBridge

/// A command the search can find.
enum LauncherCommand {
    case builtIn(BuiltInCommand)
    case plugin(PluginCommand)

    init?(id: String, plugins: PluginLibrary) {
        if let command = BuiltInCommand(rawValue: id) {
            self = .builtIn(command)
        } else if let command = plugins.commands.first(where: { $0.id == id }) {
            self = .plugin(command)
        } else {
            return nil
        }
    }

    var symbol: String {
        switch self {
        case .builtIn(let command): command.symbol
        case .plugin(let command): command.symbol
        }
    }

    /// Nil for what Sift itself can do.
    var pluginName: String? {
        switch self {
        case .builtIn: nil
        case .plugin(let command): command.pluginName
        }
    }
}

extension PluginLibrary {
    var searchable: [Command] {
        commands.map { Command(name: $0.name, otherNames: [$0.pluginName], id: $0.id) }
    }
}
