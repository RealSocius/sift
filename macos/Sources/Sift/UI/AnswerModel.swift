import AppKit
import Observation

/// One question, and what Claude has answered so far.
struct AnswerTurn: Identifiable {
    let id = UUID()
    let question: String
    var answer = ""
    var error: String?
}

@Observable
final class AnswerModel {
    /// How long a started process or a conversation the user left stays around.
    private static let keepingTime: TimeInterval = 180

    private(set) var turns: [AnswerTurn] = []
    private(set) var isAnswering = false
    /// The next question while a conversation is open.
    var draft = ""
    /// What answers, for the footer.
    private(set) var source = ""

    @ObservationIgnored var onLayoutChanged: () -> Void = {}
    @ObservationIgnored private var conversation: Conversation?
    /// What the conversation was made with, because the settings can change.
    @ObservationIgnored private var configuration: (provider: AnswerProvider, model: AnswerModelChoice)?
    @ObservationIgnored private var expiry: Timer?

    /// Whether the panel shows answers instead of search results.
    var isOpen: Bool { !turns.isEmpty }

    static func canAsk(_ query: String) -> Bool {
        QuickAISetting.isOn && query.contains { !$0.isWhitespace } && TypedPath.expand(query) == nil
    }

    /// Gets ready once the text looks like a question. Names of apps are mostly
    /// one word, so opening those never starts anything.
    func queryChanged(_ query: String) {
        guard !isOpen, Self.canAsk(query), query.split(whereSeparator: \.isWhitespace).count > 1 else { return }
        currentConversation().prepare()
        expireLater()
    }

    func ask(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering else { return }
        expiry?.invalidate()
        // One conversation keeps its model, whatever changes in the settings.
        let conversation = isOpen ? self.conversation ?? currentConversation() : currentConversation()
        draft = ""
        isAnswering = true
        turns.append(AnswerTurn(question: question))
        onLayoutChanged()
        let started = ContinuousClock.now
        conversation.ask(question) { [weak self] event in
            guard let self, let last = turns.indices.last else { return }
            switch event {
            case .text(let text):
                if turns[last].answer.isEmpty {
                    logger.info("First words after \(String(describing: ContinuousClock.now - started), privacy: .public)")
                }
                turns[last].answer += text
            case .finished:
                if turns[last].answer.isEmpty { turns[last].error = "Claude gave no answer." }
                isAnswering = false
            case .failed(let error):
                turns[last].error = error
                isAnswering = false
            }
        }
    }

    /// Returns false if there is no answer yet.
    func copyAnswer() -> Bool {
        guard let answer = turns.last?.answer, !answer.isEmpty else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(answer, forType: .string)
        return true
    }

    /// Back to searching.
    func close() {
        expiry?.invalidate()
        conversation?.end()
        conversation = nil
        configuration = nil
        turns = []
        draft = ""
        isAnswering = false
        onLayoutChanged()
    }

    /// Keeps the conversation for a while, in case the user only looks something
    /// up in another window.
    func expireLater() {
        expiry?.invalidate()
        guard conversation != nil else { return }
        expiry = .scheduledTimer(withTimeInterval: Self.keepingTime, repeats: false) { [weak self] _ in self?.close() }
    }

    func keep() {
        expiry?.invalidate()
    }

    private func currentConversation() -> Conversation {
        let wanted = (provider: AnswerProvider.saved, model: AnswerModelChoice.saved)
        if let conversation, let configuration, configuration == wanted { return conversation }
        conversation?.end()
        let new = Conversations.make(provider: wanted.provider, model: wanted.model)
        conversation = new
        configuration = wanted
        source = "\(wanted.model.name) · \(wanted.provider.name)"
        return new
    }
}
