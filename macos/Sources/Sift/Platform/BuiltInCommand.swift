import SiftBridge

/// What Sift itself can do, found by searching like an app.
enum BuiltInCommand: String, CaseIterable {
    case clipboardHistory = "sift:clipboard-history"

    static var all: [Command] {
        allCases.map { Command(name: $0.name, otherNames: [], id: $0.rawValue) }
    }

    private var name: String {
        switch self {
        case .clipboardHistory: "Clipboard History"
        }
    }

    var symbol: String {
        switch self {
        case .clipboardHistory: "clipboard"
        }
    }
}
