import SwiftUI

/// The text field at the top of a panel.
struct PanelSearchField: View {
    static let height: CGFloat = 64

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
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: IconView.size)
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
        .font(.system(size: 22))
        .padding(.horizontal, PanelLayout.contentInset)
        .frame(height: Self.height)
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
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: IconView.size, height: IconView.size)
                .background(.primary.opacity(0.08), in: Circle())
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
            // Not the secondary style, which nearly vanishes on a menu.
            .foregroundStyle(.primary.opacity(0.65))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.primary.opacity(0.08), in: Capsule())
    }
}

enum PanelLayout {
    static let footerHeight: CGFloat = 44
    /// Between the edge of the panel and its rows.
    static let listInset: CGFloat = 10
    /// Between the edge of a row and what is in it.
    static let rowInset: CGFloat = 12
    /// Where everything starts, inside or outside a row.
    static let contentInset = listInset + rowInset
    /// Follows the corners of the panel at the distance of the list.
    static let rowCornerRadius = PanelMaterial.cornerRadius - listInset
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
        .padding(.horizontal, PanelLayout.contentInset)
        .frame(height: PanelLayout.footerHeight)
    }
}

/// Makes a symbol look like the icon of an app.
struct SymbolIcon: View {
    static let size: CGFloat = 25

    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: Self.size, height: Self.size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 7))
            .frame(width: IconView.size)
    }
}

extension View {
    /// Lets rows fade out above the footer instead of cutting them off. The
    /// margin keeps the last and the selected row clear of that.
    func fadingBottomEdge() -> some View {
        contentMargins(.bottom, PanelLayout.listInset, for: .scrollContent).mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: PanelLayout.listInset)
            }
        }
    }

    func panelBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: PanelMaterial.cornerRadius))
            .background(PanelMaterial())
            .overlay { RoundedRectangle(cornerRadius: PanelMaterial.cornerRadius).strokeBorder(.primary.opacity(0.08)) }
    }

    func panelRow(isSelected: Bool) -> some View {
        padding(.horizontal, PanelLayout.rowInset)
            .frame(maxHeight: .infinity)
            .background(
                isSelected ? Color.accentColor.opacity(0.22) : .clear,
                in: RoundedRectangle(cornerRadius: PanelLayout.rowCornerRadius)
            )
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
