import Foundation
import Observation

/// What the Quick AI settings show besides the choices themselves.
@Observable
final class QuickAISettingsModel {
    private(set) var hasCommand = false
    private(set) var hasKey = false
    private(set) var keyError: String?
    /// What the user is typing.
    var newKey = ""

    var canSave: Bool { !trimmedKey.isEmpty }

    /// The user may have installed Claude Code meanwhile.
    func refresh() {
        hasCommand = ClaudeCodeConversation.findCommand() != nil
        hasKey = APIKey.isSaved
    }

    func saveKey() {
        guard canSave else { return }
        change { try APIKey.save(trimmedKey) }
    }

    func removeKey() {
        change { try APIKey.remove() }
    }

    func windowClosed() {
        newKey = ""
        keyError = nil
    }

    private var trimmedKey: String { newKey.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func change(_ action: () throws -> Void) {
        do {
            try action()
            keyError = nil
            newKey = ""
        } catch {
            keyError = error.localizedDescription
        }
        hasKey = APIKey.isSaved
    }
}
