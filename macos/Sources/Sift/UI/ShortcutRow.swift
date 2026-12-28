import SwiftUI

/// Shows a shortcut in the settings and lets the user change it.
struct ShortcutRow: View {
    static let keyboardSettings = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"

    let title: String
    let recorder: ShortcutRecorder
    /// Shown below the title if there is nothing more important to say.
    var note: Text?
    let onToggle: (ShortcutRecorder) -> Void

    var body: some View {
        LabeledContent {
            if recorder.shortcut != recorder.action.standard, !recorder.isRecording {
                Button("Reset", systemImage: "arrow.counterclockwise") { recorder.use(recorder.action.standard) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Reset to \(recorder.action.standard.label)")
            }
            Button { onToggle(recorder) } label: {
                Text(recorder.isRecording ? "Type shortcut…" : recorder.shortcut.label)
                    .frame(minWidth: 100)
            }
            .help(recorder.isRecording ? "Press Esc to cancel" : "Click to change")
            .accessibilityLabel(title)
            .accessibilityValue(recorder.isRecording ? "Recording" : recorder.shortcut.label)
        } label: {
            Text(title)
            if let errorMessage = recorder.errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            } else if recorder.isTaken {
                Text("macOS uses \(recorder.shortcut.label) too. Turn it off in [Keyboard settings](\(Self.keyboardSettings)).")
            } else {
                note
            }
        }
    }
}
