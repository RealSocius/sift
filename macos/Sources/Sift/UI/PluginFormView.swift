import SwiftUI

struct PluginFormView: View {
    let model: PluginFormModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(model.form.fields) { field in
                        PluginFieldView(field: field, model: model, isFirst: field.id == model.form.fields.first?.id)
                    }
                }
                .padding(.vertical, 22)
                .padding(.horizontal, 40)
            }
            .scrollIndicators(.never)
            // SwiftUI moves the keyboard to a hidden field without showing it.
            .onChange(of: model.focusedField?.id) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// The title on the left, what to enter on the right, and the help below.
private struct PluginFieldView: View {
    private static let titleWidth: CGFloat = 190

    let field: PluginForm.Field
    let model: PluginFormModel
    let isFirst: Bool
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(field.type == .checkbox ? "" : field.title ?? "")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .frame(width: Self.titleWidth, alignment: .trailing)
                .accessibilityHidden(true)  // The field has the title already.
            VStack(alignment: .leading, spacing: 5) {
                input
                    .focused($isFocused)
                    .accessibilityLabel(field.title ?? field.id)
                if let help = field.help {
                    Text(help).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 13))
        .onAppear { if isFirst { isFocused = true } }
        .onChange(of: isFocused) { if isFocused { model.focusedField = field } }
    }

    @ViewBuilder
    private var input: some View {
        switch field.type {
        case .text:
            TextField("", text: text, prompt: placeholder).textFieldStyle(.plain).formField(isFocused: isFocused)
        case .password:
            SecureField("", text: text, prompt: placeholder).textFieldStyle(.plain).formField(isFocused: isFocused)
        case .multiline:
            TextEditor(text: text)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .frame(height: 80)
                .padding(.vertical, 7)
                .formField(isFocused: isFocused)
        case .checkbox:
            Toggle(field.title ?? "", isOn: Binding(
                get: { model.isOn(field) }, set: { model.set(.isOn($0), for: field) }
            ))
            .toggleStyle(.checkbox)
        case .choice where field.allowsOther == true:
            SuggestingField(field: field, model: model)
                .padding(.vertical, 8)
                .formField(isFocused: isFocused)
        case .choice:
            Picker("", selection: text) {
                ForEach(field.choices ?? [], id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        case .note:
            EmptyView()
        }
    }

    private var placeholder: Text? {
        field.placeholder.map { Text($0) }
    }

    private var text: Binding<String> {
        Binding(get: { model.text(of: field) }, set: { model.set(.text($0), for: field) })
    }
}

private extension View {
    func formField(isFocused: Bool) -> some View {
        padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isFocused ? Color.accentColor : .primary.opacity(0.12), lineWidth: isFocused ? 2 : 1)
            }
    }
}
