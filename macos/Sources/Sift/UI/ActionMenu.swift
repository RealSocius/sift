import SwiftUI

/// Everything that can be done with the selected result.
struct ActionMenu: View {
    private static let width: CGFloat = 340
    private static let padding: CGFloat = 6
    private static let cornerRadius = PanelLayout.rowCornerRadius + padding

    let actions: [SearchAction]
    let selection: Int
    let onPerform: (SearchAction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                HStack {
                    Text(action.title)
                    Spacer()
                    KeyCaps(keys: action.keys)
                }
                .font(.system(size: 14))
                .frame(height: 36)
                .panelRow(isSelected: index == selection)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture { onPerform(action) }
            }
        }
        .padding(Self.padding)
        .frame(width: Self.width)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Self.cornerRadius))
        .overlay { RoundedRectangle(cornerRadius: Self.cornerRadius).strokeBorder(.primary.opacity(0.1)) }
        .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
        .padding(.trailing, PanelLayout.listInset)
        .padding(.bottom, PanelLayout.footerHeight + 8)
    }
}
