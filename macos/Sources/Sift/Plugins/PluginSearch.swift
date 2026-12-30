import Foundation

/// Runs a plugin while the user types, once they pause.
final class PluginSearch {
    private static let pause = 0.25

    private var next: DispatchWorkItem?
    private var process: ConfinedProcess?

    var isRunning: Bool { next != nil }

    /// Ends the search before, whose results nobody needs anymore.
    func start(_ call: PluginCall, onResponse: @escaping (Result<PluginResponse, Error>) -> Void) {
        cancel()
        let next = DispatchWorkItem { [weak self] in
            self?.process = call.start { response in
                self?.next = nil
                onResponse(response)
            }
        }
        self.next = next
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause, execute: next)
    }

    func cancel() {
        next?.cancel()
        next = nil
        process?.cancel()
        process = nil
    }
}
