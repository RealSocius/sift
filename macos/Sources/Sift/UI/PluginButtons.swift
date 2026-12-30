import SwiftUI

struct PluginButtons: View {
    let actions: [PluginAction]
    let onPerform: (PluginAction) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                PanelButton(symbol: action.icon ?? "", label: action.title) { onPerform(action) }
            }
        }
    }
}
