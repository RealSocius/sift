import Foundation

/// Talks to one `claude` process, which stays open between questions. Starting
/// it takes about half a second, so it helps to do that while the user types.
final class ClaudeCodeConversation: Conversation {
    private let model: AnswerModelChoice
    private var process: Process?
    private var input: FileHandle?
    private var onEvent: ((AnswerEvent) -> Void)?

    init(model: AnswerModelChoice) {
        self.model = model
    }

    deinit { stop() }

    /// Apps don't get the PATH of the user's shell, so look where installers put it.
    static func findCommand() -> URL? {
        ["\(NSHomeDirectory())/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(NSHomeDirectory())/.claude/local"]
            .map { URL(fileURLWithPath: $0).appendingPathComponent("claude") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    func prepare() {
        guard process == nil, let command = Self.findCommand() else { return }
        do {
            try start(command)
        } catch {
            logger.error("Could not start Claude Code: \(error.localizedDescription, privacy: .public)")
        }
    }

    func ask(_ question: String, onEvent: @escaping (AnswerEvent) -> Void) {
        prepare()
        guard let input else {
            onEvent(.failed(Self.findCommand() == nil
                ? "Claude Code isn’t installed. Install it, or use your own API key in Sift’s settings."
                : "Claude Code didn’t start."))
            return
        }
        self.onEvent = onEvent
        do {
            var line = try JSONSerialization.data(withJSONObject: [
                "type": "user", "message": ["role": "user", "content": question],
            ])
            line.append(UInt8(ascii: "\n"))
            try input.write(contentsOf: line)
        } catch {
            finish(.failed("Claude Code stopped unexpectedly."))
            stop()
        }
    }

    func end() {
        onEvent = nil
        stop()
    }

    private func start(_ command: URL) throws {
        let process = Process()
        process.executableURL = command
        // No tools, settings, plugins, or instructions of the user: faster, and
        // a question can never touch a file.
        process.arguments = [
            "--print", "--input-format", "stream-json", "--output-format", "stream-json", "--include-partial-messages",
            "--verbose", "--no-session-persistence", "--safe-mode", "--strict-mcp-config", "--setting-sources", "",
            "--tools", "", "--model", model.rawValue, "--effort", "low", "--system-prompt", Conversations.instructions,
        ]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        var environment = ProcessInfo.processInfo.environment
        // Installed through npm, `claude` needs `node` from beside it.
        environment["PATH"] = command.deletingLastPathComponent().path + ":/usr/bin:/bin:/usr/sbin:/sbin"
        environment["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        environment["DISABLE_AUTOUPDATER"] = "1"
        process.environment = environment

        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Otherwise writing to a process that has quit would end Sift too.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        var lines = LineBuffer()
        output.fileHandleForReading.readabilityHandler = { [weak self, weak process] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            let events = lines.append(data).compactMap(Self.event)
            DispatchQueue.main.async {
                // A process that was replaced has nothing to say anymore.
                guard let self, let process, self.process === process else { return }
                events.forEach(self.finish)
                if data.isEmpty {
                    self.finish(.failed("Claude Code stopped unexpectedly."))
                    self.stop()
                }
            }
        }
        try process.run()
        self.process = process
        self.input = input.fileHandleForWriting
    }

    private func finish(_ event: AnswerEvent) {
        let onEvent = onEvent
        if case .text = event {} else { self.onEvent = nil }
        onEvent?(event)
    }

    private func stop() {
        try? input?.close()
        process?.terminate()
        input = nil
        process = nil
    }

    private static func event(_ line: Data) -> AnswerEvent? {
        guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        switch message["type"] as? String {
        case "stream_event":
            return (message["event"] as? [String: Any]).flatMap(MessageStream.text).map(AnswerEvent.text)
        case "result":
            guard message["is_error"] as? Bool == true else { return .finished }
            return .failed(message["result"] as? String ?? "Claude Code could not answer.")
        default:
            return nil
        }
    }
}

/// Puts lines back together that arrive in pieces.
private struct LineBuffer {
    private var rest = Data()

    mutating func append(_ data: Data) -> [Data] {
        rest.append(data)
        var lines = rest.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        rest = lines.popLast().map { Data($0) } ?? Data()
        return lines.map { Data($0) }
    }
}
