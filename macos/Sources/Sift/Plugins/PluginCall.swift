import Foundation

/// One run of a plugin.
struct PluginCall: Hashable {
    let command: PluginCommand
    /// Added to those of the command.
    var arguments: [String] = []
    /// What the user entered in a form.
    var values: [String: PluginValue] = [:]

    /// Calls `onResponse` on the main thread, unless the returned process is
    /// cancelled. Ends the plugin after `timeout` seconds.
    func start(timeout: Double = 60, onResponse: @escaping (Result<PluginResponse, Error>) -> Void) -> ConfinedProcess {
        let process = ConfinedProcess()
        DispatchQueue.global(qos: .userInitiated).async {
            let response = Result { try respond(with: process, timeout: timeout) }
            DispatchQueue.main.async {
                if !process.isCancelled { onResponse(response) }
            }
        }
        return process
    }

    private func respond(with process: ConfinedProcess, timeout: Double) throws -> PluginResponse {
        let environment = try PluginEnvironment.variables(for: command)
        let output = try process.run(
            command.run + arguments, in: command.folder, environment: environment,
            input: JSONEncoder().encode(["values": values]), timeout: timeout
        )
        let decoder = JSONDecoder()
        decoder.userInfo[PluginImage.foldersKey] = [command.folder] + [environment["SIFT_DATA"]].compactMap(\.self).map {
            URL(fileURLWithPath: $0)
        }
        do {
            return try decoder.decode(PluginResponse.self, from: output)
        } catch {
            throw PluginError("The plugin’s answer can’t be read. " + PluginDecoding.explain(error))
        }
    }
}
