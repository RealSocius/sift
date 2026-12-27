import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var model: SettingsModel
    @AppStorage(FileSource.key) private var fileSource = FileSource.spotlight
    @AppStorage(FileSearchSetting.key) private var searchesFiles = true

    var body: some View {
        Form {
            Section("General") {
                shortcutRow
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchesAtLogin },
                    set: { model.setLaunchesAtLogin($0) }
                ))
            }
            Section("Search") {
                Toggle(isOn: $searchesFiles) {
                    Text("Search files")
                    Text("Find files and folders in your home folder by name.")
                }
                if searchesFiles {
                    fileSourceRow
                    fullDiskAccessRow
                }
            }
            Section("Privacy") { historyRow }
            Section("Updates") { updateRow }
        }
        .formStyle(.grouped)
        .onChange(of: fileSource) { model.indexer.refresh() }
        .onChange(of: searchesFiles) { model.indexer.refresh() }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var shortcutRow: some View {
        LabeledContent {
            if model.shortcut != .standard, !model.isRecording {
                Button("Reset", systemImage: "arrow.counterclockwise") { model.use(.standard) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Reset to \(Shortcut.standard.label)")
            }
            Button {
                model.isRecording ? model.cancelRecording() : model.startRecording()
            } label: {
                Text(model.isRecording ? "Type shortcut…" : model.shortcut.label)
                    .frame(minWidth: 100)
            }
            .help(model.isRecording ? "Press Esc to cancel" : "Click to change")
            .accessibilityLabel("Shortcut")
            .accessibilityValue(model.isRecording ? "Recording" : model.shortcut.label)
        } label: {
            Text("Open Sift")
            if let error = model.shortcutError {
                Text(error).foregroundStyle(.red)
            } else if model.isShortcutTaken {
                Text("macOS uses \(model.shortcut.label) too. Turn it off in [Keyboard settings](\(Self.keyboardSettings)).")
            } else if model.isCommandSpaceTaken {
                Text("To use ⌘Space, first turn off Spotlight’s shortcut in [Keyboard settings](\(Self.keyboardSettings)).")
            }
        }
    }

    private var fileSourceRow: some View {
        Picker(selection: $fileSource) {
            Text("Spotlight").tag(FileSource.spotlight)
            Text("Sift").tag(FileSource.sift)
        } label: {
            Text("File index")
            switch fileSource {
            case .spotlight:
                Text("Sift’s own index is faster and misses nothing, but uses a little more memory.")
            case .sift where model.indexer.index == nil:
                Text("Reading your files. macOS may ask for access to some folders.")
            case .sift where model.indexer.unreadable.isEmpty:
                Text("\(model.indexer.count) files and folders, always up to date.")
            case .sift:
                Text("\(model.indexer.count) files and folders. Spotlight covers those Sift may not read.")
            }
        }
    }

    private var fullDiskAccessRow: some View {
        LabeledContent {
            if model.hasFullDiskAccess {
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Allow…") { FullDiskAccess.openSettings() }
            }
        } label: {
            Text("Full Disk Access")
            Text(model.hasFullDiskAccess
                ? "Results include iCloud Drive and other protected folders."
                : "Needed to find files in iCloud Drive. Turn on Sift, then quit and reopen it.")
        }
    }

    private var historyRow: some View {
        LabeledContent {
            Button(model.isHistoryCleared ? "Cleared" : "Clear…") { model.isConfirmingClear = true }
                .disabled(model.isHistoryCleared)
                .confirmationDialog("Clear usage history?", isPresented: $model.isConfirmingClear) {
                    Button("Clear History", role: .destructive) { model.clearHistory() }
                } message: {
                    Text("Sift forgets what you open and what you typed to find it. You can’t undo this.")
                }
        } label: {
            Text("Usage history")
            if let error = model.historyError {
                Text(error).foregroundStyle(.red)
            } else {
                Text("Ranks what you open often higher. It never leaves this Mac.")
            }
        }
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
            case .idle: Text("Sift goes online only when you check.")
            case .checking: Text("Checking GitHub…")
            case .upToDate: Text("You have the latest version.")
            case .available: Text("Sift will restart.")
            case .installing: Text("Installing. Sift will restart.")
            case .failed(let error): Text(error).foregroundStyle(.red)
            }
        }
    }

    private static let keyboardSettings = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }
}
