import SwiftUI

/// The text field at the top of a panel.
struct PanelSearchField: View {
    static let height: CGFloat = 54

    var symbol = "magnifyingglass"
    /// Shows a button to go back instead of the symbol.
    var onBack: (() -> Void)?
    let prompt: String
    @Binding var text: String
    var isSearching = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            if let onBack {
                PanelButton(symbol: "chevron.left", label: "Back", onPress: onBack)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 26)
            }
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($isFocused)
            if isSearching {
                ProgressView()
                    .controlSize(.small)
                    // Most searches are done before it would show.
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeIn(duration: 0.1).delay(0.15)), removal: .identity
                    ))
                    .accessibilityLabel("Searching")
            }
        }
        .font(.system(size: 17))
        .padding(.horizontal, 18)
        .frame(height: Self.height)
        .overlay(alignment: .bottom) { Divider() }
        .onAppear { isFocused = true }
    }
}

struct PanelButton: View {
    let symbol: String
    let label: String
    let onPress: () -> Void

    var body: some View {
        Button(action: onPress) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel(label)
        .help(label)
    }
}

/// What a key does with the selected row.
struct KeyHint: View {
    let action: String
    var keys = "↩"

    var body: some View {
        HStack(spacing: 6) {
            Text(action)
            KeyCaps(keys: keys)
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
    }
}

struct KeyCaps: View {
    let keys: String

    var body: some View {
        Text(keys)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
    }
}

enum PanelLayout {
    static let footerHeight: CGFloat = 40
}

/// The bar at the bottom of a panel: what is shown, and what the keys do.
struct PanelFooter<Status: View, Keys: View>: View {
    @ViewBuilder let status: Status
    @ViewBuilder let keys: Keys

    var body: some View {
        HStack(spacing: 16) {
            status
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            HStack(spacing: 14) { keys }.fixedSize()  // A long status gives way instead.
        }
        .padding(.horizontal, 18)
        .frame(height: PanelLayout.footerHeight)
        .background(.primary.opacity(0.025))
        .overlay(alignment: .top) { Divider() }
    }
}

/// Makes a symbol look like the icon of an app.
struct SymbolIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 21, height: 21)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 5))
            .frame(width: 26)
    }
}

extension View {
    func panelBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(PanelMaterial.tint)
            .clipShape(RoundedRectangle(cornerRadius: PanelMaterial.cornerRadius))
            .background(PanelMaterial())
            .overlay { RoundedRectangle(cornerRadius: PanelMaterial.cornerRadius).strokeBorder(.primary.opacity(0.12)) }
    }

    func panelRow(isSelected: Bool) -> some View {
        padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(
                isSelected ? Color.primary.opacity(0.07) : .clear,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
