import SwiftUI

/// A text field that suggests choices while the user types.
struct SuggestingField: View {
    private static let rowHeight: CGFloat = 28
    private static let maxVisibleRows = 6

    let field: PluginForm.Field
    let model: PluginFormModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("", text: Binding(
                    get: { model.text(of: field) }, set: { model.type($0, in: field) }
                ))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            if isSuggesting { list }
        }
    }

    private var isSuggesting: Bool {
        model.focusedField?.id == field.id && !model.suggestions.isEmpty
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.suggestions.enumerated()), id: \.offset) { index, suggestion in
                        Text(suggestion)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: Self.rowHeight)
                            .panelRow(isSelected: index == model.highlightedSuggestion)
                            .onTapGesture { model.acceptSuggestion(at: index) }
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(height: CGFloat(min(model.suggestions.count, Self.maxVisibleRows)) * Self.rowHeight)
            .onAppear { proxy.scrollTo(model.highlightedSuggestion) }
            .onChange(of: model.highlightedSuggestion) { _, index in proxy.scrollTo(index) }
        }
        .padding(.bottom, 6)
    }
}
