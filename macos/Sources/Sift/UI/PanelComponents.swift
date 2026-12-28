import SwiftUI

/// The text field at the top of a panel.
struct PanelSearchField: View {
    static let height: CGFloat = 60

    let symbol: String
    let prompt: String
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($isFocused)
        }
        .font(.system(size: 22))
        .padding(.horizontal, 18)
        .frame(height: Self.height)
        .onAppear { isFocused = true }
    }
}

/// What a key does with the selected row.
struct KeyHint: View {
    let action: String
    var keys = "↩"

    var body: some View {
        Text("\(action) \(keys)").font(.system(size: 12)).foregroundStyle(.secondary)
    }
}

extension View {
    func panelBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    func panelRow(isSelected: Bool) -> some View {
        padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(
                isSelected ? Color.accentColor.opacity(0.25) : .clear,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
