import SwiftUI

struct SettingsView: View {
    let model: SettingsModel
    @AppStorage(FileSource.key) private var fileSource = FileSource.spotlight
    @AppStorage(FileSearchSetting.key) private var searchesFiles = true
    @AppStorage(SuggestionSetting.key) private var showsSuggestions = true
    @AppStorage(ClipboardSetting.key) private var keepsClipboard = false

    var body: some View {
        Form {
            Section("General") {
                ShortcutRow(
                    title: "Open Sift", recorder: model.searchShortcut, note: commandSpaceNote,
                    onToggle: model.toggleRecording
                )
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchesAtLogin },
                    set: { model.setLaunchesAtLogin($0) }
                ))
            }
            Section("Search") {
                Toggle(isOn: $showsSuggestions) {
                    Text("Show favorites and suggestions")
                    Text("What you open often, before you type. ⇧⌘F makes the selected result a favorite.")
                }
                Toggle(isOn: $searchesFiles) {
                    Text("Search files")
                    Text("Find files and folders in your home folder by name.")
                }
                if searchesFiles {
                    fileSourceRow
                    fullDiskAccessRow
                }
            }
            Section("Clipboard") {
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
            Section("Privacy") {
                ClearingRow(
                    title: "Usage history",
                    explanation: "Ranks what you open often higher. It never leaves this Mac.",
                    warning: "Sift forgets what you open and what you typed to find it, but keeps your favorites. You can’t undo this.",
                    clearing: model.usageClearing
                )
                ClearingRow(
                    title: "Clipboard history",
                    explanation: "What you copied in the last 30 days. It never leaves this Mac.",
                    warning: "Sift forgets everything you copied. You can’t undo this.",
                    clearing: model.clipboardClearing
                )
            }
            Section("Updates") { updateRow }
        }
        .formStyle(.grouped)
        .onChange(of: fileSource) { model.indexer.refresh() }
        .onChange(of: searchesFiles) { model.indexer.refresh() }
        .onChange(of: keepsClipboard) { model.clipboardSettingChanged() }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var commandSpaceNote: Text? {
        guard model.isCommandSpaceTaken else { return nil }
        return Text("To use ⌘Space, first turn off Spotlight’s shortcut in [Keyboard settings](\(ShortcutRow.keyboardSettings)).")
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

    /// A menu, because a list could make the window taller than the screen.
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

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }
}
