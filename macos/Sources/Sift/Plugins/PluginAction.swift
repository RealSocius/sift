import AppKit

/// Something the user can do with an entry.
struct PluginAction: Decodable {
    enum Effect {
        case open(URL)
        case copy(PluginCopy)
        /// Runs the plugin again with these arguments.
        case run([String])
    }

    let title: String
    /// Name of an SF Symbol. Makes it a button on a widget.
    let icon: String?
    /// Whether Return runs it on a widget, wherever its button is.
    let isDefault: Bool
    let shortcut: PluginShortcut?
    /// Asked before the action runs.
    let confirm: String?
    let effect: Effect

    private enum CodingKeys: String, CodingKey {
        case title, icon, shortcut, confirm, open, copy, run
        case isDefault = "default"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        icon = try container.decodeIfPresent(String.self, forKey: .icon)
        isDefault = try container.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        shortcut = try container.decodeIfPresent(PluginShortcut.self, forKey: .shortcut)
        confirm = try container.decodeIfPresent(String.self, forKey: .confirm)
        if let url = try container.decodeIfPresent(URL.self, forKey: .open) {
            effect = .open(url)
        } else if let copy = try container.decodeIfPresent(PluginCopy.self, forKey: .copy) {
            effect = .copy(copy)
        } else if let arguments = try container.decodeIfPresent([String].self, forKey: .run) {
            effect = .run(arguments)
        } else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath, debugDescription: "An action needs “open”, “copy”, or “run”"
            ))
        }
    }
}

/// Keys such as "cmd+shift+m".
struct PluginShortcut: Decodable {
    let character: String
    let modifiers: NSEvent.ModifierFlags

    private static let modifierNames: [String: NSEvent.ModifierFlags] = [
        "cmd": .command, "shift": .shift, "opt": .option, "ctrl": .control,
    ]

    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        let keys = text.lowercased().split(separator: "+").map(String.init)
        let modifiers = keys.dropLast().compactMap { Self.modifierNames[$0] }
        guard let character = keys.last, character.count == 1, modifiers.count == keys.count - 1, !modifiers.isEmpty else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath, debugDescription: "“\(text)” isn’t a shortcut like “cmd+shift+m”"
            ))
        }
        self.character = character
        self.modifiers = NSEvent.ModifierFlags(modifiers)
    }

    /// As menus show it, such as "⇧⌘M".
    var label: String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + character.uppercased()
    }
}
