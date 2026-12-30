import SwiftUI

struct PluginSettings: View {
    let model: SettingsModel
    @AppStorage(PluginSetting.key) private var allowsPlugins = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $allowsPlugins) {
                    Text("Allow plugins")
                    Text("Plugins are programs that can do anything you can, and go online. Only add those you trust.")
                }
                if allowsPlugins { pluginFolderRow }
            }
            if !model.plugins.widgets.isEmpty { PluginWidgetSettings(widgets: model.plugins.widgets) }
        }
        .formStyle(.grouped)
        .onChange(of: allowsPlugins) { model.plugins.reload() }
    }

    private var pluginFolderRow: some View {
        LabeledContent {
            Button("Open Folder") { model.openPluginFolder() }
        } label: {
            Text("Installed plugins")
            Text(model.plugins.pluginNames.isEmpty ? "None yet" : model.plugins.pluginNames.joined(separator: ", "))
            ForEach(model.plugins.problems) { problem in
                Text("\(problem.plugin): \(problem.reason)").foregroundStyle(.red)
            }
        }
    }
}
