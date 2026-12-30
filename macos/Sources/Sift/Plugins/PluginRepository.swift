import Foundation

/// The Git repository in a plugin's folder. Not on the main thread.
struct PluginRepository {
    /// Seconds, because it may download a lot.
    private static let timeout: Double = 120
    /// Git knows this one without it being in the repository.
    private static let emptyTree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"

    let folder: URL
    let process: ConfinedProcess

    static func exists(in folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path)
    }

    /// Downloads a repository into a new folder, without running anything in it.
    static func clone(_ address: PluginAddress, to folder: URL, with process: ConfinedProcess) throws -> PluginRepository {
        let parent = folder.deletingLastPathComponent()
        do {
            _ = try run(["--version"], in: parent, with: process)
        } catch {
            throw PluginError("This needs Git, which comes with Apple’s Command Line Tools.")
        }
        do {
            _ = try run(["clone", "--quiet", "--", address.repository, folder.path], in: parent, with: process)
        } catch {
            throw PluginError("Git couldn’t download this. Check the address, your connection, and that you have access.")
        }
        return PluginRepository(folder: folder, process: process)
    }

    /// The version in use.
    func currentCommit() throws -> String {
        try line(["rev-parse", "--verify", "HEAD"])
    }

    /// Looks for a newer version and downloads it, but doesn't use it yet.
    /// Nil if there is none, or if the plugin doesn't follow a repository.
    func fetchNewerCommit() throws -> String? {
        guard (try? line(["rev-parse", "--verify", "@{upstream}"])) != nil else { return nil }
        do {
            _ = try run(["fetch", "--quiet"])
        } catch {
            throw PluginError("Couldn’t check for updates. Check your connection and that you still have access.")
        }
        let current = try currentCommit()
        let latest = try line(["rev-parse", "--verify", "@{upstream}"])
        let common = try? line(["merge-base", current, latest])
        // The user may have changes that aren't published.
        if common == latest { return nil }
        guard common == current else {
            throw PluginError("The repository was rewritten and no longer continues this version. To get the new one, remove the plugin and add it again.")
        }
        return latest
    }

    func manifest(at commit: String) throws -> PluginManifest {
        let data: Data
        do {
            data = try run(["show", "\(commit):plugin.json"])
        } catch {
            throw PluginError("This repository isn’t a Sift plugin. It has no plugin.json at the top level.")
        }
        do {
            return try PluginManifest.read(data, in: nil)
        } catch {
            throw PluginError("There is a mistake in the plugin.json. " + PluginDecoding.explain(error))
        }
    }

    /// What is different in the other version: its commits, then every changed line.
    func changes(to commit: String) throws -> String {
        let range = "HEAD..\(commit)"
        let commits = try run(["log", "--no-color", "--no-show-signature", "--format=• %s", range])
        let diff = ["diff", "--no-color", "--no-ext-diff", "--no-textconv", range]
        // Otherwise a .gitattributes in the plugin could hide its changes by
        // calling them binary. Git before 2.41 can't ignore that file.
        let lines = try (try? run(["--attr-source=\(Self.emptyTree)"] + diff)) ?? run(diff)
        return String(decoding: commits, as: UTF8.self) + "\n" + String(decoding: lines, as: UTF8.self)
    }

    /// Switches to exactly this version, even if there is a newer one by now.
    func update(to commit: String) throws {
        do {
            _ = try run(["merge", "--quiet", "--ff-only", commit])
        } catch {
            throw PluginError("Files in the plugin’s folder were changed, so it can’t be updated. Undo that, or remove the plugin and add it again.")
        }
    }

    private func line(_ arguments: [String]) throws -> String {
        String(decoding: try run(arguments), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func run(_ arguments: [String]) throws -> Data {
        try Self.run(arguments, in: folder, with: process)
    }

    private static func run(_ arguments: [String], in folder: URL, with process: ConfinedProcess) throws -> Data {
        // Without these, a repository or the user's own setup could start programs.
        let options = ["core.hooksPath=/dev/null", "core.fsmonitor=false", "submodule.recurse=false"]
        do {
            return try process.run(
                ["git"] + options.flatMap { ["-c", $0] } + arguments,
                in: folder, environment: PluginEnvironment.gitVariables, timeout: timeout
            )
        } catch {
            logger.error("git \(arguments.first ?? "", privacy: .public) failed: \(error.localizedDescription)")
            throw error
        }
    }
}
