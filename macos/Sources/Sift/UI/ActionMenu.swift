import SwiftUI

/// Everything that can be done with the selected row.
struct ActionMenu: View {
    struct Entry {
        let title: String
        let keys: String?
    }

    private static let width: CGFloat = 340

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
                .font(.system(size: 13))
                .frame(height: 32)
                .panelRow(isSelected: index == selection)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture { onPerform(index) }
            }
        }
        .padding(6)
        .frame(width: Self.width)
        .panelOverlay()
    }
}

extension View {
    /// Floats above the bar with the keys.
    func panelOverlay() -> some View {
        background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
            .shadow(radius: 12)
            .padding(.trailing, 10)
            .padding(.bottom, PanelLayout.footerHeight + 8)
    }
}
