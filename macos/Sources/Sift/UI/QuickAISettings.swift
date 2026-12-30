import SwiftUI

struct QuickAISettings: View {
    private static let installation = "https://code.claude.com/docs/en/setup"
    private static let keys = "https://platform.claude.com/settings/keys"

    @Bindable var state: QuickAISettingsModel
    @AppStorage(QuickAISetting.key) private var isOn = true
    @AppStorage(QuickAISetting.providerKey) private var provider = AnswerProvider.standard
    @AppStorage(QuickAISetting.modelKey) private var model = AnswerModelChoice.standard

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $isOn) {
                    Text("Quick AI")
                    Text("Type a question and press ⇥. Only then does Sift send it to Anthropic.")
                }
                if isOn {
                    providerRow
                    if provider == .api { keyRow }
                    modelRow
                }
            }
        }
        .formStyle(.grouped)
    }

    private var providerRow: some View {
        Picker(selection: $provider) {
            ForEach(AnswerProvider.allCases, id: \.self) { Text($0.name).tag($0) }
        } label: {
            Text("Answers come through")
            switch provider {
            case .claudeCode where state.hasCommand: Text("Uses the account you’re signed in to there.")
            case .claudeCode: Text("Not found on this Mac. [Install Claude Code](\(Self.installation)) and sign in.")
            case .api: Text("Anthropic bills your key for each question.")
            }
        }
    }

    private var modelRow: some View {
        Picker(selection: $model) {
            ForEach(AnswerModelChoice.allCases, id: \.self) { Text($0.name).tag($0) }
        } label: {
            Text("Model")
            switch model {
            case .haiku: Text("The fastest.")
            case .sonnet: Text("Slightly slower, better with harder questions.")
            case .opus: Text("The most thorough, and the slowest.")
            }
        }
    }

    private var keyRow: some View {
        LabeledContent {
            if state.hasKey {
                Button("Remove") { state.removeKey() }
            } else {
                SecureField("API key", text: $state.newKey, prompt: Text("sk-ant-…"))
                    .labelsHidden()
                    .frame(width: 180)
                    .onSubmit { state.saveKey() }
                Button("Save") { state.saveKey() }.disabled(!state.canSave)
            }
        } label: {
            Text("Anthropic API key")
            if let keyError = state.keyError {
                Text(keyError).foregroundStyle(.red)
            } else if state.hasKey {
                Text("Saved in your keychain.")
            } else {
                Text("Stays in your keychain. [Create one](\(Self.keys))")
            }
        }
    }
}
