import SwiftUI

struct SearchSettings: View {
    let model: SettingsModel
    @AppStorage(FileSource.key) private var fileSource = FileSource.standard
    @AppStorage(FileSearchSetting.key) private var searchesFiles = true
    @AppStorage(StartSetting.key) private var showsStart = true
    @AppStorage(WebSearch.key) private var searchesWeb = true
    @AppStorage(WebSearch.engineKey) private var searchEngine = SearchEngine.standard
    @AppStorage(WebSearch.customAddressKey) private var customAddress = ""

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $showsStart) {
                    Text("Show favorites and recent items")
                    Text("Before you type. ⇧⌘F makes the selected result a favorite.")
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
            Section {
                Toggle(isOn: $searchesWeb) {
                    Text("Search the web")
                    Text("Comes first if nothing else fits what you type, and is always in the top five.")
                }
                if searchesWeb {
                    Picker("Search engine", selection: $searchEngine) {
                        ForEach(SearchEngine.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    if searchEngine == .custom { customAddressRow }
                }
            }
            Section {
                ClearingRow(
                    title: "Usage history",
                    explanation: "Ranks what you open often higher. It never leaves this Mac.",
                    warning: "Sift forgets what you open and what you typed to find it, but keeps your favorites. You can’t undo this.",
                    clearing: model.usageClearing
                )
            }
        }
        .formStyle(.grouped)
        .onChange(of: fileSource) { model.indexer.refresh() }
        .onChange(of: searchesFiles) { model.indexer.refresh() }
    }

    private var customAddressRow: some View {
        LabeledContent {
            TextField("Address", text: $customAddress, prompt: Text("https://example.com/search?q=%s"))
                .labelsHidden()
                .autocorrectionDisabled()
                .frame(width: 280)
        } label: {
            Text("Address")
            if customAddress.isEmpty || WebSearch.url(for: "test", address: customAddress) != nil {
                Text("With %s for the text.")
            } else {
                Text("Needs https:// and %s.").foregroundStyle(.red)
            }
        }
    }

    private var fileSourceRow: some View {
        Picker(selection: $fileSource) {
            Text("Sift").tag(FileSource.sift)
            Text("Spotlight").tag(FileSource.spotlight)
        } label: {
            Text("File index")
            switch fileSource {
            case .spotlight:
                Text("Sift’s own index is much faster and forgives typos, but uses more memory.")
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
}
