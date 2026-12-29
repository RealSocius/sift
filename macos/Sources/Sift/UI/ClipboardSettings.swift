import SwiftUI

struct ClipboardSettings: View {
    let model: SettingsModel
    @AppStorage(ClipboardSetting.key) private var keepsClipboard = false

    var body: some View {
        Form {
            Section {
                clipboardToggle
                if keepsClipboard {
                    ShortcutRow(
                        title: "Open clipboard history", recorder: model.clipboardShortcut,
                        onToggle: model.toggleRecording
                    )
                    pasteRow
                    ignoredAppsRow
                }
            }
            Section {
                ClearingRow(
                    title: "Clipboard history",
                    explanation: "What you copied in the last 30 days. It never leaves this Mac.",
                    warning: "Sift forgets everything you copied. You can’t undo this.",
                    clearing: model.clipboardClearing
                )
            }
        }
        .formStyle(.grouped)
        .onChange(of: keepsClipboard) { model.clipboardSettingChanged() }
    }

    private var clipboardToggle: some View {
        Toggle(isOn: $keepsClipboard) {
            Text("Keep clipboard history")
            if keepsClipboard, model.clipboard.isBlocked {
                Text("macOS doesn’t let Sift read the clipboard. Allow it in [Privacy settings](\(ClipboardSetting.systemSettings)).")
                    .foregroundStyle(.red)
            } else {
                Text("Remembers text and images for 30 days, but not what password managers mark as secret.")
            }
        }
    }

    private var pasteRow: some View {
        LabeledContent {
            if model.canPaste {
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Allow…") { Paster.requestAccess() }
            }
        } label: {
            Text("Paste into apps")
            Text(model.canPaste
                ? "↩ pastes into the app you’re using."
                : "Needs Accessibility access. Without it, ↩ only copies.")
        }
    }

    private var ignoredAppsRow: some View {
        LabeledContent {
            Menu(model.ignoredApps.isEmpty ? "None" : model.ignoredApps.count == 1 ? "1 app" : "\(model.ignoredApps.count) apps") {
                Button("Add…") { model.chooseIgnoredApps() }
                if !model.ignoredApps.isEmpty {
                    Section("Stop ignoring") {
                        ForEach(model.ignoredApps) { app in
                            Button(app.name) { model.stopIgnoring(app) }
                        }
                    }
                }
            }
            .fixedSize()
        } label: {
            Text("Ignored apps")
            Text("Sift doesn’t remember what you copy in these apps.")
        }
    }
}
