import Foundation
import Observation

/// A form from a plugin, with what the user entered.
@Observable
final class PluginFormModel {
    let form: PluginForm
    private var values: [String: PluginValue]
    /// The field the keyboard is in.
    var focusedField: PluginForm.Field? {
        didSet { if focusedField?.id != oldValue?.id { suggestions = [] } }
    }
    /// Choices for the focused field. Empty while they are hidden.
    private(set) var suggestions: [String] = []
    private(set) var highlightedSuggestion = 0

    init(_ form: PluginForm) {
        self.form = form
        values = form.fields.reduce(into: [:]) { values, field in
            switch field.type {
            case .note: break
            case .checkbox: values[field.id] = field.value ?? .isOn(false)
            // What the menu shows until the user changes it.
            case .choice where field.allowsOther != true: values[field.id] = field.value ?? .text(field.choices?.first ?? "")
            case .text, .multiline, .password, .choice: values[field.id] = field.value ?? .text("")
            }
        }
    }

    var entered: [String: PluginValue] { values }

    func text(of field: PluginForm.Field) -> String {
        guard case .text(let text) = values[field.id] else { return "" }
        return text
    }

    func isOn(_ field: PluginForm.Field) -> Bool {
        values[field.id] == .isOn(true)
    }

    func set(_ value: PluginValue, for field: PluginForm.Field) {
        values[field.id] = value
    }

    /// Suggests what contains the text the user is typing.
    func type(_ text: String, in field: PluginForm.Field) {
        guard text != self.text(of: field) else { return }
        set(.text(text), for: field)
        suggest((field.choices ?? []).filter { $0 != text && $0.localizedStandardContains(text) })
    }

    /// Returns false if the focused field has no suggestions.
    func showAllSuggestions() -> Bool {
        guard let field = focusedField, field.type == .choice, let choices = field.choices else { return false }
        suggest(choices)
        highlightedSuggestion = choices.firstIndex(of: text(of: field)) ?? 0
        return true
    }

    func hideSuggestions() {
        suggestions = []
    }

    func moveSuggestion(by offset: Int) {
        guard !suggestions.isEmpty else { return }
        highlightedSuggestion = (highlightedSuggestion + offset + suggestions.count) % suggestions.count
    }

    func acceptSuggestion(at index: Int) {
        guard let field = focusedField, suggestions.indices.contains(index) else { return }
        set(.text(suggestions[index]), for: field)
        hideSuggestions()
    }

    private func suggest(_ newSuggestions: [String]) {
        suggestions = newSuggestions
        highlightedSuggestion = 0
    }
}
