import Foundation

/// One run of a plugin.
struct PluginCall: Hashable {
    private static let timeout: Double = 60

    let command: PluginCommand
    /// Added to those of the command.
    var arguments: [String] = []
    /// What the user entered in a form.
    var values: [String: PluginValue] = [:]

    /// Calls `onResponse` on the main thread, unless the returned process is cancelled.
    func start(onResponse: @escaping (Result<PluginResponse, Error>) -> Void) -> ConfinedProcess {
        let process = ConfinedProcess()
        DispatchQueue.global(qos: .userInitiated).async {
            let response = Result { try respond(with: process) }
            DispatchQueue.main.async {
                if !process.isCancelled { onResponse(response) }
            }
        }
        return process
    }

    private func respond(with process: ConfinedProcess) throws -> PluginResponse {
        let output = try process.run(
            command.run + arguments, in: command.folder, environment: PluginEnvironment.variables(for: command),
            input: JSONEncoder().encode(["values": values]), timeout: Self.timeout
        )
        do {
            return try JSONDecoder().decode(PluginResponse.self, from: output)
        } catch {
            throw PluginError("The plugin’s answer can’t be read. " + PluginDecoding.explain(error))
        }
    }
}
