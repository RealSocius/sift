import Foundation

/// Whether ⇥ asks Claude what is typed, and how.
enum QuickAISetting {
    static let key = "quickAI"
    static let providerKey = "quickAIProvider"
    static let modelKey = "quickAIModel"

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

/// Who answers. Both use Claude; they differ in who pays and how fast they start.
enum AnswerProvider: String, CaseIterable {
    /// The `claude` command, with the account the user signed in to there.
    case claudeCode
    /// Anthropic's API, with the user's own key.
    case api

    static let standard = AnswerProvider.claudeCode

    static var saved: AnswerProvider {
        UserDefaults.standard.string(forKey: QuickAISetting.providerKey).flatMap(Self.init) ?? standard
    }

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .api: "Your API key"
        }
    }
}

enum AnswerModelChoice: String, CaseIterable {
    case haiku = "claude-haiku-5-5"
    case sonnet = "claude-sonnet-5-6"
    case opus = "claude-opus-5-6"

    static let standard = AnswerModelChoice.haiku

    static var saved: AnswerModelChoice {
        UserDefaults.standard.string(forKey: QuickAISetting.modelKey).flatMap(Self.init) ?? standard
    }

    var name: String {
        switch self {
        case .haiku: "Haiku 5.5"
        case .sonnet: "Sonnet 5.6"
        case .opus: "Opus 5.6"
        }
    }
}
