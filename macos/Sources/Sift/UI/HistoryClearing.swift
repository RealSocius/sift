import Observation

/// Asks before clearing a history and shows how it went.
@Observable
final class HistoryClearing {
    // Here because @State needs a macro the Command Line Tools don't include.
    var isConfirming = false
    private(set) var isCleared = false
    private(set) var errorMessage: String?

    @ObservationIgnored private let clearHistory: () throws -> Void

    init(clearHistory: @escaping () throws -> Void) {
        self.clearHistory = clearHistory
    }

    /// Asks without the user having pressed the button.
    func ask() {
        reset()
        isConfirming = true
    }

    func clear() {
        do {
            try clearHistory()
            isCleared = true
            errorMessage = nil
        } catch {
            logger.error("Could not clear a history: \(error.localizedDescription, privacy: .public)")
            errorMessage = "Couldn’t clear the history."
        }
    }

    func reset() {
        isCleared = false
        errorMessage = nil
    }
}
