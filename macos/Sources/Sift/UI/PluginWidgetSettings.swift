import SwiftUI

/// Lets the user choose which widgets the search shows.
struct PluginWidgetSettings: View {
    let widgets: [PluginCommand]
    @State private var shown = PluginWidgetSetting.shown

    var body: some View {
        Section {
            ForEach(widgets, id: \.id) { widget in
                Toggle(isOn: isShown(widget)) {
                    Text(verbatim: widget.name)
                    Text(verbatim: widget.pluginName)
                }
                .disabled(isFull && !shown.contains(widget.id))
            }
        } header: {
            Text("Widgets")
            Text("Shown above your favorites. They run whenever you open Sift, up to \(PluginWidgetSetting.maxCount) at once.")
        }
    }

    /// Doesn't count those of plugins that are gone.
    private var isFull: Bool {
        widgets.filter { shown.contains($0.id) }.count >= PluginWidgetSetting.maxCount
    }

    private func isShown(_ widget: PluginCommand) -> Binding<Bool> {
        Binding { shown.contains(widget.id) } set: { isOn in
            if isOn { shown.insert(widget.id) } else { shown.remove(widget.id) }
            PluginWidgetSetting.shown = shown
        }
    }
}
