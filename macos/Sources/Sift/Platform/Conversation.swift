import Foundation

enum AnswerEvent {
    /// The next piece of the answer.
    case text(String)
    case finished
    /// With what to tell the user. Nothing follows.
    case failed(String)
}

/// Questions and answers that build on each other. Use it from the main thread,
/// which also gets the events.
protocol Conversation: AnyObject {
    /// Gets ready for the first question, so that its answer comes sooner.
    func prepare()
    /// Only one question at a time.
    func ask(_ question: String, onEvent: @escaping (AnswerEvent) -> Void)
    /// Stops at once, even in the middle of an answer. No events follow.
    func end()
}

enum Conversations {
    static func make(provider: AnswerProvider, model: AnswerModelChoice) -> Conversation {
        switch provider {
        case .claudeCode: ClaudeCodeConversation(model: model)
        case .api: APIConversation(model: model)
        }
    }

    static var instructions: String {
        """
        You answer quick questions typed into a launcher on a Mac. Start with the answer itself, in the language of \
        the question, and keep it short: usually one to four sentences. Use a short list or a code block only where it \
        helps, and no headings or tables. You can't search the web or see the user's files; say so if a question needs \
        that. Today is \(Date.now.formatted(date: .complete, time: .omitted)).
        """
    }
}
