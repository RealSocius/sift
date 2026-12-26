import AppKit
import Carbon.HIToolbox

/// The key held with Space to open Sift. Set it with
/// `defaults write dev.sift.Sift shortcutModifier command`.
enum ShortcutModifier: String {
    case option, command, control

    /// Option unless set: by default Command-Space opens Spotlight and
    /// Control-Space switches input sources.
    static var saved: ShortcutModifier {
        UserDefaults.standard.string(forKey: "shortcutModifier").flatMap(Self.init) ?? .option
    }

    var carbon: UInt32 {
        switch self {
        case .option: UInt32(optionKey)
        case .command: UInt32(cmdKey)
        case .control: UInt32(controlKey)
        }
    }

    var cocoa: NSEvent.ModifierFlags {
        switch self {
        case .option: .option
        case .command: .command
        case .control: .control
        }
    }
}
