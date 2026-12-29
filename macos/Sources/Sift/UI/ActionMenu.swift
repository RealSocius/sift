import SwiftUI

/// Everything that can be done with the selected result.
struct ActionMenu: View {
    private static let width: CGFloat = 340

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
                .font(.system(size: 13))
                .frame(height: 32)
                .panelRow(isSelected: index == selection)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture { onPerform(action) }
            }
        }
        .padding(6)
        .frame(width: Self.width)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
        .shadow(radius: 12)
        .padding(.trailing, 10)
        .padding(.bottom, PanelLayout.footerHeight + 8)
    }
}
