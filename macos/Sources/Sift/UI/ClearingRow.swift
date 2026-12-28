import SwiftUI

/// Clears one of Sift's histories from the settings.
struct ClearingRow: View {
    let title: String
    let explanation: String
    let warning: String
    @Bindable var clearing: HistoryClearing

    var body: some View {
        LabeledContent {
            Button(clearing.isCleared ? "Cleared" : "Clear…") { clearing.isConfirming = true }
                .disabled(clearing.isCleared)
                .confirmationDialog("Clear \(title.lowercased())?", isPresented: $clearing.isConfirming) {
                    Button("Clear History", role: .destructive) { clearing.clear() }
                } message: {
                    Text(warning)
                }
        } label: {
            Text(title)
            if let errorMessage = clearing.errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            } else {
                Text(explanation)
            }
        }
    }
}
