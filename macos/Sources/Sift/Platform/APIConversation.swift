import Foundation

/// Talks to Anthropic's Messages API with the user's own key.
final class APIConversation: Conversation {
    private let model: AnswerModelChoice
    private var messages: [[String: String]] = []
    private var task: Task<Void, Never>?

    init(model: AnswerModelChoice) {
        self.model = model
    }

    func prepare() {}

    func ask(_ question: String, onEvent: @escaping (AnswerEvent) -> Void) {
        guard let key = APIKey.read() else {
            onEvent(.failed("Add your Anthropic API key in Sift’s settings first."))
            return
        }
        let messages = messages + [["role": "user", "content": question]]
        task = Task { @MainActor [weak self, model] in
            do {
                var answer = ""
                let request = try Self.request(key: key, model: model, messages: messages)
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200 else {
                    var body = Data()
                    for try await byte in bytes { body.append(byte) }
                    throw AnswerError(message: Self.explain(status: status, body: body))
                }
                for try await line in bytes.lines where line.hasPrefix("data:") {
                    guard let event = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any]
                    else { continue }
                    if let text = MessageStream.text(event) {
                        answer += text
                        onEvent(.text(text))
                    }
                    if let problem = MessageStream.problem(event) { throw AnswerError(message: problem) }
                }
                try Task.checkCancellation()
                // Only what was answered, so that a failed question can be asked
                // again. The API also refuses messages without text.
                if !answer.isEmpty { self?.messages = messages + [["role": "assistant", "content": answer]] }
                onEvent(.finished)
            } catch {
                guard !Task.isCancelled else { return }
                onEvent(.failed(error.localizedDescription))
            }
        }
    }

    func end() {
        task?.cancel()
    }

    private static var url: URL {
        #if DEV
        if let url = ProcessInfo.processInfo.environment["SIFT_API_URL"].flatMap(URL.init) { return url }
        #endif
        return URL(string: "https://api.anthropic.com/v1/messages")!
    }

    private static func request(key: String, model: AnswerModelChoice, messages: [[String: String]]) throws -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model.rawValue,
            "max_tokens": 16000,
            "stream": true,
            "output_config": ["effort": "low"],  // Thinks less, answers sooner.
            "system": Conversations.instructions,
            "messages": messages,
        ])
        return request
    }

    private static func explain(status: Int, body: Data) -> String {
        if status == 401 { return "Anthropic doesn’t accept this API key. Check it in Sift’s settings." }
        let error = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? [String: Any]
        return error?["message"] as? String ?? "Anthropic answered with error \(status)."
    }
}

private struct AnswerError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Reads the events of the Messages API, which Claude Code passes on unchanged.
enum MessageStream {
    static func text(_ event: [String: Any]) -> String? {
        guard event["type"] as? String == "content_block_delta", let delta = event["delta"] as? [String: Any],
              delta["type"] as? String == "text_delta" else { return nil }
        return delta["text"] as? String
    }

    /// Why the answer ends early, or nil if it doesn't.
    static func problem(_ event: [String: Any]) -> String? {
        switch event["type"] as? String {
        case "error":
            (event["error"] as? [String: Any])?["message"] as? String ?? "The connection to Anthropic broke off."
        case "message_delta" where (event["delta"] as? [String: Any])?["stop_reason"] as? String == "refusal":
            "Claude declined to answer this."
        default: nil
        }
    }
}
