import Foundation

/// The environment variables plugins run with.
enum PluginEnvironment {
    private static let fallbackPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    /// Where the user's shell looks for programs such as node. Apps don't get
    /// this from macOS. Takes a moment the first time.
    private static let path: String = {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        do {
            let output = try ConfinedProcess().run(
                // Interactive, because many people set it in .zshrc.
                [shell, "-lic", "/usr/bin/printenv PATH"], in: FileManager.default.homeDirectoryForCurrentUser,
                environment: common.merging(["PATH": fallbackPath]) { $1 }, timeout: 10
            )
            // The shell may greet the user first.
            if let path = String(decoding: output, as: UTF8.self).split(whereSeparator: \.isNewline).last {
                return String(path)
            }
        } catch {
            logger.error("Could not ask the shell for its search path: \(error.localizedDescription)")
        }
        return fallbackPath
    }()

    private static let common: [String: String] = {
        let own = ProcessInfo.processInfo.environment
        let inherited = own.filter { ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR"].contains($0.key) }
        return inherited.merging(["LANG": own["LANG"] ?? "en_US.UTF-8"]) { $1 }
    }()

    /// Asks the shell in the background, so that the first plugin starts faster.
    static func prepare() {
        DispatchQueue.global(qos: .utility).async { _ = path }
    }

    /// For Git, which has no window to ask for a password. The agent holds the
    /// keys for private repositories. Not on the main thread, because of `path`.
    static var gitVariables: [String: String] {
        let agent = ProcessInfo.processInfo.environment.filter { $0.key == "SSH_AUTH_SOCK" }
        return common.merging(agent) { $1 }.merging(["PATH": path, "GIT_TERMINAL_PROMPT": "0"]) { $1 }
    }

    /// Where a plugin can keep its data. May not exist yet.
    static func dataFolder(of pluginID: String) throws -> URL {
        try ApplicationSupport.folder().appendingPathComponent("plugins/\(pluginID)")
    }

    /// Creates the folder where the plugin can keep its data. Not on the main
    /// thread, because of `path`.
    static func variables(for command: PluginCommand) throws -> [String: String] {
        let data = try dataFolder(of: command.pluginID)
        try FileManager.default.createDirectory(
            at: data, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        return common.merging(["PATH": path, "SIFT_DATA": data.path]) { $1 }
    }
}
