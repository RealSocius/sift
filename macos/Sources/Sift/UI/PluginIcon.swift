import SwiftUI

struct PluginIcon: View {
    let command: PluginCommand

    var body: some View {
        if let image = command.image {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: SymbolIcon.size, height: SymbolIcon.size)
                .frame(width: IconView.size)
        } else {
            SymbolIcon(symbol: command.symbol, color: .indigo)
        }
    }
}
