import SwiftUI

struct GeneralSettings: View {
    let model: SettingsModel

    var body: some View {
        Form {
            Section {
                ShortcutRow(
                    title: "Open Sift", recorder: model.searchShortcut, note: commandSpaceNote,
                    onToggle: model.toggleRecording
                )
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchesAtLogin },
                    set: { model.setLaunchesAtLogin($0) }
                ))
            }
            Section { updateRow }
        }
        .formStyle(.grouped)
    }

    private var commandSpaceNote: Text? {
        guard model.isCommandSpaceTaken else { return nil }
        return Text("To use ⌘Space, first turn off Spotlight’s shortcut in [Keyboard settings](\(ShortcutRow.keyboardSettings)).")
    }

    private var updateRow: some View {
        LabeledContent {
            switch model.updater.state {
            case .checking, .installing:
                ProgressView().controlSize(.small)
            case .available(let new):
                Button("Update to \(new)") { model.updater.install() }
                    .buttonStyle(.borderedProminent)
            case .idle, .upToDate, .failed:
                Button("Check for Updates") { model.updater.check() }
            }
        } label: {
            Text("Sift \(version)")
            switch model.updater.state {
            case .idle: Text("Besides Quick AI, Sift goes online only when you check.")
            case .checking: Text("Checking GitHub…")
            case .upToDate: Text("You have the latest version.")
            case .available: Text("Sift will restart.")
            case .installing: Text("Installing. Sift will restart.")
            case .failed(let error): Text(error).foregroundStyle(.red)
            }
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }
}
