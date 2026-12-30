import SwiftUI

/// Everything that can be done with the selected row.
struct ActionMenu: View {
    struct Entry {
        let title: String
        let keys: String?
    }

    private static let width: CGFloat = 340
    private static let padding: CGFloat = 6
    private static let cornerRadius = PanelLayout.rowCornerRadius + padding

    let entries: [Entry]
    let selection: Int
    let onPerform: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                HStack {
                    Text(entry.title).lineLimit(1)
                    Spacer()
                    if let keys = entry.keys { KeyCaps(keys: keys) }
                }
                .font(.system(size: 14))
                .frame(height: 36)
                .panelRow(isSelected: index == selection)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture { onPerform(index) }
            }
        }
        .padding(Self.padding)
        .frame(width: Self.width)
        .panelOverlay(cornerRadius: Self.cornerRadius)
    }
}

extension View {
    /// Floats above the bar with the keys.
    func panelOverlay(cornerRadius: CGFloat) -> some View {
        background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay { RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.primary.opacity(0.1)) }
            .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
            .padding(.trailing, PanelLayout.listInset)
            .padding(.bottom, PanelLayout.footerHeight + 8)
    }
}
