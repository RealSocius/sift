import Foundation

/// Talks to one `claude` process, which stays open between questions. Starting
/// it takes about half a second, so it helps to do that while the user types.
final class ClaudeCodeConversation: Conversation {
    private let model: AnswerModelChoice
    private var process: ConfinedProcess?
    private var input: FileHandle?
    /// Only read while something holds on to it.
    private var output: FileHandle?
    private var onEvent: ((AnswerEvent) -> Void)?
    /// What was answered so far, for a new process if this one ends.
    private var exchanges: [(question: String, answer: String)] = []
    private var question = ""
    private var answer = ""
    /// Whether the process doesn't know `exchanges` yet.
    private var needsHistory = false
    /// Whether it ended before anyone asked, so getting ready again is no use.
    private var endedUnasked = false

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
        guard !endedUnasked else { return }
        startIfNeeded()
    }

    private func startIfNeeded() {
        guard process == nil, let command = Self.findCommand() else { return }
        do {
            try start(command)
        } catch {
            logger.error("Could not start Claude Code: \(error.localizedDescription, privacy: .public)")
        }
    }

    func ask(_ question: String, onEvent: @escaping (AnswerEvent) -> Void) {
        startIfNeeded()
        guard let input else {
            onEvent(.failed(Self.findCommand() == nil
                ? "Claude Code isn’t installed. Install it, or use your own API key in Sift’s settings."
                : "Claude Code didn’t start."))
            return
        }
        self.onEvent = onEvent
        self.question = question
        answer = ""
        do {
            var line = try JSONSerialization.data(withJSONObject: [
                "type": "user", "message": ["role": "user", "content": needsHistory ? withHistory(question) : question],
            ])
            line.append(UInt8(ascii: "\n"))
            try input.write(contentsOf: line)
            needsHistory = false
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
        let arguments = [
            command.path,
            // No tools, settings, plugins, or instructions of the user: faster,
            // and a question can never touch a file.
            "--print", "--input-format", "stream-json", "--output-format", "stream-json", "--include-partial-messages",
            "--verbose", "--no-session-persistence", "--safe-mode", "--strict-mcp-config", "--setting-sources", "",
            "--tools", "", "--model", model.rawValue, "--effort", "low", "--system-prompt", Conversations.instructions,
        ]
        var environment = ProcessInfo.processInfo.environment
        // Installed through npm, `claude` needs `node` from beside it.
        environment["PATH"] = command.deletingLastPathComponent().path + ":/usr/bin:/bin:/usr/sbin:/sbin"
        environment["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        environment["DISABLE_AUTOUPDATER"] = "1"

        // Any program can replace the command, so it must not get Sift's access.
        let process = ConfinedProcess()
        let (input, output) = try process.open(
            arguments, in: FileManager.default.temporaryDirectory, environment: environment
        )
        self.process = process
        self.input = input
        self.output = output
        needsHistory = !exchanges.isEmpty

        var lines = LineBuffer()
        output.readabilityHandler = { [weak self, weak process] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            let events = lines.append(data).compactMap(Self.event)
            DispatchQueue.main.async {
                // A process that was replaced has nothing to say anymore.
                guard let self, let process, self.process === process else { return }
                events.forEach(self.finish)
                if data.isEmpty {
                    self.endedUnasked = self.onEvent == nil
                    self.finish(.failed("Claude Code stopped unexpectedly."))
                    self.stop()
                }
            }
        }
    }

    private func withHistory(_ question: String) -> String {
        let earlier = exchanges.map { "I asked: \($0.question)\nYou answered: \($0.answer)" }
        return "Earlier in this conversation:\n\n\(earlier.joined(separator: "\n\n"))\n\nMy next question: \(question)"
    }

    private func finish(_ event: AnswerEvent) {
        let onEvent = onEvent
        switch event {
        case .text(let text): answer += text
        case .finished:
            if onEvent != nil, !answer.isEmpty { exchanges.append((question, answer)) }
            self.onEvent = nil
        case .failed: self.onEvent = nil
        }
        onEvent?(event)
    }

    private func stop() {
        try? input?.close()
        output?.readabilityHandler = nil
        process?.cancel()
        input = nil
        output = nil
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
