import SwiftUI

/// Asks before something that is hard to undo.
struct PluginConfirmation: View {
    private static let width: CGFloat = 340

    let action: PluginAction

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(action.title).font(.system(size: 14, weight: .semibold))
            Text(action.confirm ?? "").font(.system(size: 13))
            HStack(spacing: 16) {
                Spacer()
                KeyHint(action: "Cancel", keys: "esc")
                KeyHint(action: action.title)
            }
        }
        .padding(16)
        .frame(width: Self.width)
        .panelOverlay(cornerRadius: PanelLayout.rowCornerRadius + 6)
        .accessibilityElement(children: .combine)
    }
}
