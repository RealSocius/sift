import AppKit
import Carbon.HIToolbox

/// What a system-wide shortcut opens.
enum ShortcutAction: UInt32 {
    case search = 1, clipboard

    var standard: Shortcut {
        switch self {
        // By default Command-Space opens Spotlight and Control-Space switches
        // input sources.
        case .search: Shortcut(keyCode: kVK_Space, modifiers: .option)
        case .clipboard: Shortcut(keyCode: kVK_ANSI_V, modifiers: [.control, .option])
        }
    }

    fileprivate var keyCodeKey: String {
        switch self {
        case .search: "shortcutKeyCode"
        case .clipboard: "clipboardShortcutKeyCode"
        }
    }

    fileprivate var modifiersKey: String {
        switch self {
        case .search: "shortcutModifiers"
        case .clipboard: "clipboardShortcutModifiers"
        }
    }
}

/// A key combination that works in every app.
struct Shortcut: Equatable {
    let keyCode: Int
    let modifiers: NSEvent.ModifierFlags

    static let commandSpace = Shortcut(keyCode: kVK_Space, modifiers: .command)

    private static let usableModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    init(keyCode: Int, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(Self.usableModifiers)
    }

    /// Nil if the keys are needed for typing, such as a letter on its own.
    init?(event: NSEvent) {
        self.init(keyCode: Int(event.keyCode), modifiers: event.modifierFlags)
        guard isFunctionKey || !modifiers.isDisjoint(with: [.control, .option, .command]) else { return nil }
    }

    // MARK: Storage

    /// Up to 0.1.1 only the key held with Space could change.
    private static let legacyKey = "shortcutModifier"

    static func saved(for action: ShortcutAction) -> Shortcut {
        let defaults = UserDefaults.standard
        if let keyCode = defaults.object(forKey: action.keyCodeKey) as? Int,
           let modifiers = defaults.object(forKey: action.modifiersKey) as? Int {
            return Shortcut(keyCode: keyCode, modifiers: .init(rawValue: UInt(bitPattern: modifiers)))
        }
        guard action == .search else { return action.standard }
        switch defaults.string(forKey: legacyKey) {
        case "command": return .commandSpace
        case "control": return Shortcut(keyCode: kVK_Space, modifiers: .control)
        default: return action.standard
        }
    }

    func save(for action: ShortcutAction) {
        let defaults = UserDefaults.standard
        defaults.set(keyCode, forKey: action.keyCodeKey)
        defaults.set(Int(bitPattern: modifiers.rawValue), forKey: action.modifiersKey)
        if action == .search { defaults.removeObject(forKey: Self.legacyKey) }
    }

    // MARK: Conversions

    var carbonModifiers: UInt32 {
        var result = 0
        if modifiers.contains(.control) { result |= controlKey }
        if modifiers.contains(.option) { result |= optionKey }
        if modifiers.contains(.shift) { result |= shiftKey }
        if modifiers.contains(.command) { result |= cmdKey }
        return UInt32(result)
    }

    /// As menus show it, such as "⌥Space".
    var label: String {
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        return result + (Self.namedKeys[keyCode]?.name ?? typedCharacter?.uppercased() ?? "Key \(keyCode)")
    }

    /// The key as `NSMenuItem.keyEquivalent` expects it.
    var menuKey: String {
        Self.namedKeys[keyCode]?.menuKey ?? typedCharacter ?? ""
    }

    /// Whether macOS has an enabled shortcut on the same keys, which wins.
    var isUsedBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let shortcuts = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return shortcuts.contains { entry in
            guard entry[kHISymbolicHotKeyEnabled] as? Bool == true,
                  entry[kHISymbolicHotKeyCode] as? Int == keyCode,
                  var other = entry[kHISymbolicHotKeyModifiers] as? Int else { return false }
            // Function keys carry the Fn flag even when Fn isn't held.
            if isFunctionKey { other &= ~Int(kEventKeyModifierFnMask) }
            return other == Int(carbonModifiers)
        }
    }

    private var isFunctionKey: Bool {
        Self.functionKeys.contains(keyCode)
    }

    /// What the key types without modifiers in the current keyboard layout.
    private var typedCharacter: String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(keyCode),
                UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters
            )
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length)
        return text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty ? nil : text
    }

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    /// Keys that type nothing visible.
    private static let namedKeys: [Int: (name: String, menuKey: String)] = {
        func special(_ code: Int) -> String { String(UnicodeScalar(UInt16(code))!) }
        var keys: [Int: (name: String, menuKey: String)] = [
            kVK_Space: ("Space", " "),
            kVK_Return: ("↩", "\r"),
            kVK_Tab: ("⇥", "\t"),
            kVK_Delete: ("⌫", "\u{8}"),
            kVK_ForwardDelete: ("⌦", special(NSDeleteFunctionKey)),
            kVK_UpArrow: ("↑", special(NSUpArrowFunctionKey)),
            kVK_DownArrow: ("↓", special(NSDownArrowFunctionKey)),
            kVK_LeftArrow: ("←", special(NSLeftArrowFunctionKey)),
            kVK_RightArrow: ("→", special(NSRightArrowFunctionKey)),
            kVK_Home: ("↖", special(NSHomeFunctionKey)),
            kVK_End: ("↘", special(NSEndFunctionKey)),
            kVK_PageUp: ("⇞", special(NSPageUpFunctionKey)),
            kVK_PageDown: ("⇟", special(NSPageDownFunctionKey)),
        ]
        for (index, keyCode) in functionKeys.enumerated() {
            keys[keyCode] = ("F\(index + 1)", special(NSF1FunctionKey + index))
        }
        return keys
    }()
}
